import 'dart:async';

import 'age_lock.dart';
import 'card.dart';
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
    required this.userName,
    ModelClient? client,
  }) : _client = client ?? ModelClient() {
    messages = store.messages(chatId);
  }

  final StoryStore store;
  final int chatId;
  final CharacterCard card;
  final ModelConnection? Function() connection;
  final String Function() userName;
  final ModelClient _client;

  void Function()? onChange;

  late List<Message> messages;

  /// The reply being written, or null when nothing is.
  String? draft;

  /// The reply that is being written again, if any.
  int? rerolling;

  /// What went wrong last, in plain words.
  String? problem;

  StreamSubscription<String>? _stream;
  int _turn = 0;

  bool get busy => draft != null;
  bool get canUndo => !busy && store.canUndo(chatId);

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
    rerolling = messages.last.id;
    _write();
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
    if (card.ageStatus.locked && breaksAgeLock(text)) {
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
    if (card.ageStatus.locked && breaksAgeLock(text)) {
      _say(_lockNotice);
      return false;
    }
    return true;
  }

  String get _lockNotice => card.ageStatus == AgeStatus.minor
      ? 'This card has someone who is, or may be, under 18, so nothing '
            'romantic or sexual can happen.'
      : "${card.name}'s card doesn't clearly say they're an adult, so nothing "
            'romantic or sexual can happen.';

  void _write() {
    final model = connection();
    if (model == null) {
      rerolling = null;
      _say('Connect a model first, in Settings.');
      return;
    }
    draft = '';
    problem = null;
    final history = rerolling == null
        ? messages
        : messages.sublist(0, messages.length - 1);
    final prompt = buildPrompt(
      card: card,
      messages: history,
      userName: userName(),
    );
    _stream = _client
        .reply(model, prompt)
        .listen(
          (text) {
            if (card.ageStatus.locked && breaksAgeLock(text)) {
              _finish(save: false, because: _lockNotice);
              return;
            }
            draft = text;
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
    if (save && text.isNotEmpty) {
      if (rerolling == null) {
        store.addMessage(chatId, _turn, Message.character([text]));
      } else {
        final old = messages.last;
        store.changeMessage(
          chatId,
          _turn,
          Message.character(
            [...old.versions, text],
            active: old.versions.length,
            id: old.id,
          ),
        );
      }
    }
    rerolling = null;
    _reload();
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
