import 'dart:async';

import 'age_lock.dart';
import 'card.dart';
import 'lorebook.dart';
import 'message_part.dart';
import 'model_client.dart';
import 'prompt.dart';
import 'story_store.dart';

/// One open chat: sends, streams, stops, rerolls and undoes.
///
/// Only text that was shown is ever saved.
class ChatSession {
  ChatSession({
    required this.store,
    required this.chatId,
    required this.card,
    required this.connection,
    required this.persona,
    this.settings = _noSettings,
    ModelClient? client,
  }) : _client = client ?? ModelClient() {
    messages = store.messages(chatId);
  }

  final StoryStore store;
  final int chatId;
  final CharacterCard card;
  final ModelConnection? Function() connection;
  final Persona Function() persona;
  final ReplySettings Function() settings;
  final ModelClient _client;

  static ReplySettings _noSettings() => const ReplySettings();

  void Function()? onChange;

  late List<Message> messages;

  /// The reply being written, or null when nothing is.
  String? draft;

  /// The reply that [draft] will change, when it isn't a new one.
  int? rewriting;

  /// What [draft] carries on from, when continuing a reply.
  String? _base;

  /// The lore the last reply was given.
  List<LoreEntry> usedLore = const [];

  /// What went wrong last, in plain words.
  String? problem;

  StreamSubscription<String>? _stream;
  int _turn = 0;

  bool get busy => draft != null;
  bool get canUndo => !busy && store.canUndo(chatId);

  /// Whether romance and sexual content are off, for either side's age.
  bool get locked => card.ageStatus.locked || _personaAge == AgeStatus.minor;

  AgeStatus get _personaAge => ageStatusOf(persona().about);

  /// Whether the character still owes an answer to something they noticed.
  bool get awaitingReply =>
      !busy &&
      messages.isNotEmpty &&
      messages.last.fromUser &&
      reachesCharacter(messages.last.parts);

  /// Returns false when the message was turned away and should be kept.
  bool send(List<MessagePart> parts) {
    if (busy || parts.isEmpty) return false;
    if (!_allowed(parts)) return false;
    _turn = store.nextTurn(chatId);
    store.addMessage(chatId, _turn, Message.user(parts));
    _reload();
    // Nobody hears a thought, so there is nothing to answer.
    if (reachesCharacter(parts)) _write();
    return true;
  }

  /// Asks again after a lost connection, as part of the same turn.
  void retry() {
    if (!awaitingReply) return;
    _turn = store.nextTurn(chatId) - 1;
    _write();
  }

  void reroll() {
    if (busy || messages.isEmpty || messages.last.fromUser) return;
    _turn = store.nextTurn(chatId);
    rewriting = messages.last.id;
    _write();
  }

  /// Adds to the last reply, as part of the same message.
  void continueReply() {
    if (busy || messages.isEmpty || messages.last.fromUser) return;
    _turn = store.nextTurn(chatId);
    rewriting = messages.last.id;
    _base = messages.last.reply;
    _write();
  }

  /// Writes a message the user could send. Nothing is saved or sent.
  Stream<String> suggest() {
    final model = connection();
    if (model == null) {
      return Stream.error(
        const ModelException('Connect a model first, in Settings.'),
      );
    }
    final you = persona().nameOr;
    return _client
        .reply(
          model,
          _asking(
            _prompt(messages),
            "[Scene: pause here. Write $you's next message instead, in $you's "
            'own voice. Keep it short, put actions between asterisks, and '
            'write nothing for ${card.name}.]',
          ),
          settings: settings(),
        )
        .map((text) {
          if (locked && breaksAgeLock(text)) throw ModelException(_lockNotice);
          return text;
        });
  }

  void stop() {
    if (busy) _finish(save: true);
  }

  void showVersion(Message message, int version) {
    if (busy) return;
    _change(
      Message.character(message.versions, active: version, id: message.id),
    );
  }

  bool editUser(Message message, List<MessagePart> parts) {
    if (busy || parts.isEmpty || !_allowed(parts)) return false;
    _change(Message.user(parts, id: message.id));
    return true;
  }

  bool editReply(Message message, String text) {
    if (busy || text.trim().isEmpty) return false;
    if (locked && breaksAgeLock(text)) {
      _say(_lockNotice);
      return false;
    }
    _change(
      Message.character(
        [...message.versions]..[message.active] = text.trim(),
        active: message.active,
        id: message.id,
      ),
    );
    return true;
  }

  void delete(Message message) {
    if (busy) return;
    store.deleteMessage(chatId, store.nextTurn(chatId), message.id);
    _reload();
  }

  void undo() {
    if (!canUndo) return;
    store.undo(chatId);
    problem = null;
    _reload();
  }

  void dismissProblem() => _say(null);

  /// Saves what was shown and stops the model.
  void close() {
    onChange = null;
    stop();
  }

  bool _allowed(List<MessagePart> parts) {
    final text = parts.map((part) => part.text).join(' ');
    if (looksLikeKey(text)) {
      _say(
        "That looks like a key, so it wasn't sent. Keys go in "
        'Settings, under Model.',
      );
      return false;
    }
    if (locked && breaksAgeLock(text)) {
      _say(_lockNotice);
      return false;
    }
    return true;
  }

  String get _lockNotice => !card.ageStatus.locked
      ? 'Your persona is under 18, so nothing romantic or sexual can happen.'
      : card.ageStatus == AgeStatus.minor
      ? 'This card has someone who is, or may be, under 18, so nothing '
            'romantic or sexual can happen.'
      : "${card.name}'s card doesn't clearly say they're an adult, so nothing "
            'romantic or sexual can happen.';

  void _write() {
    final model = connection();
    if (model == null) {
      rewriting = _base = null;
      _say('Connect a model first, in Settings.');
      return;
    }
    draft = _base ?? '';
    problem = null;
    final base = _base;
    var prompt = _prompt(
      rewriting == null || base != null
          ? messages
          : messages.sublist(0, messages.length - 1),
    );
    if (base != null) {
      prompt = _asking(
        prompt,
        '[Scene: ${card.name} carries on from exactly where that stopped. '
        'Write only what comes next.]',
      );
    }
    _stream = _client
        .reply(model, prompt, settings: settings())
        .listen(
          (text) {
            if (locked && breaksAgeLock(text)) {
              _finish(save: false, because: _lockNotice);
              return;
            }
            draft = base == null ? text : _joined(base, text);
            onChange?.call();
          },
          onError: (Object error) => _finish(
            save: true,
            because: error is ModelException
                ? error.message
                : 'Something went wrong while writing the reply.',
          ),
          onDone: () => _finish(save: true),
          cancelOnError: true,
        );
    onChange?.call();
  }

  void _finish({required bool save, String? because}) {
    final text = draft?.trim();
    if (text == null) return;
    unawaited(_stream?.cancel());
    _stream = null;
    draft = null;
    problem = because;
    if (save && text.isNotEmpty && text != _base) {
      if (rewriting == null) {
        store.addMessage(chatId, _turn, Message.character([text]));
      } else {
        final old = messages.last;
        store.changeMessage(
          chatId,
          _turn,
          _base == null
              ? Message.character(
                  [...old.versions, text],
                  active: old.versions.length,
                  id: old.id,
                )
              : Message.character(
                  [...old.versions]..[old.active] = text,
                  active: old.active,
                  id: old.id,
                ),
        );
      }
    }
    rewriting = _base = null;
    _reload();
  }

  List<PromptMessage> _prompt(List<Message> history) {
    usedLore = loreFor(card.lorebook, recentText(history));
    return buildPrompt(
      card: card,
      messages: history,
      persona: persona(),
      note: store.chatNote(chatId),
      lore: usedLore,
      locked: locked,
      contextTokens: settings().contextTokens,
    );
  }

  /// Adds a last request, keeping the sides alternating.
  static List<PromptMessage> _asking(List<PromptMessage> prompt, String ask) {
    final last = prompt.last;
    return last.role == 'user'
        ? [
            ...prompt.take(prompt.length - 1),
            (role: 'user', content: '${last.content}\n\n$ask'),
          ]
        : [...prompt, (role: 'user', content: ask)];
  }

  static String _joined(String base, String more) {
    if (more.isEmpty) return base;
    final close =
        RegExp(r'^[\s,.;:!?…]').hasMatch(more) || RegExp(r'\s$').hasMatch(base);
    return close ? '$base$more' : '$base $more';
  }

  void _change(Message message) {
    store.changeMessage(chatId, store.nextTurn(chatId), message);
    _reload();
  }

  void _say(String? text) {
    problem = text;
    onChange?.call();
  }

  void _reload() {
    messages = store.messages(chatId);
    onChange?.call();
  }
}
