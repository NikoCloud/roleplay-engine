import 'dart:async';

import 'package:engine/engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../chat_look.dart';
import '../languages.dart';
import '../files.dart';
import '../widgets/attachments.dart';
import '../widgets/common.dart';
import '../widgets/kinds.dart';
import 'connect_screen.dart';
import 'lorebooks_screen.dart';
import 'memory_screen.dart';
import 'models_screen.dart';
import 'personality_screen.dart';
import 'personas_screen.dart';
import 'presets_screen.dart';
import 'settings_screen.dart';
import 'stats_screen.dart';
import 'themes_screen.dart';
import 'turn_log_screen.dart';

Future<void> openChat(BuildContext context, int chatId, int characterId) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(chatId: chatId, characterId: characterId),
      ),
    );

/// A chat in its character's colors, menus included.
class ChatScreen extends StatelessWidget {
  const ChatScreen({
    required this.chatId,
    required this.characterId,
    super.key,
  });

  final int chatId;
  final int characterId;

  @override
  Widget build(BuildContext context) => Theme(
    data: AppScope.of(
      context,
    ).themeFor(chatId).themeFor(AppScope.of(context).colorsOf(characterId)),
    child: _Chat(chatId: chatId, characterId: characterId),
  );
}

class _Chat extends StatefulWidget {
  const _Chat({required this.chatId, required this.characterId});

  final int chatId;
  final int characterId;

  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  static const _newest = ValueKey('newest');

  final _text = KindController();

  /// What goes along with the next message.
  final _files = <NewFile>[];
  final _scroll = ScrollController();
  ChatSession? _open;
  StreamSubscription<String>? _suggesting;
  late AppModel _app;

  /// Messages up to this one were here when the chat opened.
  int _lastOld = 0;

  ChatSession get _chat => _open!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = AppScope.of(context);
    if (_open case final chat?) {
      // It may have been changed from here.
      chat
        ..card = _app.card(widget.characterId)
        ..refreshOpening();
      _prepare();
      return;
    }
    final chat = _open = ChatSession(
      store: _app.store,
      chatId: widget.chatId,
      card: _app.card(widget.characterId),
      connection: () => _app.connectionFor(widget.chatId),
      persona: () => _app.persona,
      settings: () => _app.repliesFor(widget.chatId),
      preset: () => _app.presetFor(widget.chatId),
      rules: () => _app.rules,
      profile: () => _app.profile(widget.characterId),
      keepsTrack: () => _app.keepsTrack,
      lore: () => _app.loreOf(widget.characterId),
      client: _app.client,
    );
    if (chat.messages.isNotEmpty) _lastOld = chat.messages.last.id;
    chat.onChange = _changed;
    _offers =
        _app.store.chatSettings(widget.chatId)['format'] != 'kept' &&
        chat.messages.length > 1 &&
        chat.unsorted.isNotEmpty;
    _prepare();
  }

  @override
  void dispose() {
    _undid?.close();
    unawaited(_suggesting?.cancel());
    _open?.close();
    // Refreshes the chat list once this screen is gone.
    scheduleMicrotask(_app.chatChanged);
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The opening this chat waits for. Nothing is shown or sent until the model
  /// has sorted it, or its way of writing would set the pattern.
  int? get _waitsFor => _chat.messages.length == 1
      ? _app.openingToSort(widget.characterId, _chat.messages.single)
      : null;

  /// Whether to ask what to do about replies in another format. Only when the
  /// chat opens, so nothing pops up in the middle of a story.
  bool _offers = false;

  Widget _offer() => _bar(
    const Text(
      "Some of this chat isn't in the app's format, and new replies may copy "
      'that. Converting changes the colors, never the words.',
    ),
    [
      TextButton(
        onPressed: () {
          setState(() => _offers = false);
          _app.setChatSetting(widget.chatId, 'format', 'kept');
        },
        child: const Text('Keep'),
      ),
      FilledButton(
        onPressed: _working ? null : _chat.sortReplies,
        child: const Text('Convert'),
      ),
    ],
  );

  Widget _bar(Widget text, List<Widget> buttons) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: _Lifted(
      shape: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xF0000000),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            text,
            const SizedBox(height: 8),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              children: buttons,
            ),
          ],
        ),
      ),
    ),
  );

  /// What was asked for already, so a failure isn't repeated forever.
  int? _asked;

  void _prepare() {
    final opening = _waitsFor;
    final model = _app.connectionFor(widget.chatId);
    if (opening == null || model == null) return;
    if (_asked == opening && _app.readingProblem(widget.characterId) != null) {
      return;
    }
    _asked = opening;
    // Not now, because it tells this very screen to redraw.
    scheduleMicrotask(() {
      if (mounted) _app.wantOpening(widget.characterId, opening, model);
    });
  }

  Widget _waiting() {
    if (_chat.sorting case final sorting?) {
      return _panel(
        progress: sorting.done / sorting.all,
        text: 'Converting, ${sorting.done} of ${sorting.all}',
        button: ('Cancel', _chat.stopSorting),
      );
    }
    final problem = _app.readingProblem(widget.characterId);
    final offline = _app.connectionFor(widget.chatId) == null;
    final failed = problem != null && !_app.isReading(widget.characterId);
    return _panel(
      progress: offline || failed ? 1 : null,
      text: offline
          ? 'Connect a model to start. It gets the story ready.'
          : failed
          ? problem
          : 'Getting the story ready…',
      button: offline
          ? ('Connect a model', () => openConnect(context))
          : failed
          ? (
              'Try again',
              () {
                _asked = null;
                _prepare();
              },
            )
          : null,
    );
  }

  /// Stands in for the whole chat. Without [progress] it just turns, and at 1
  /// there's nothing to wait for.
  Widget _panel({
    required double? progress,
    required String text,
    (String, VoidCallback)? button,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: _Lifted(
        shape: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xEB0E1218),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (progress != 1) ...[
                CircularProgressIndicator(
                  value: progress == 0 ? null : progress,
                ),
                const SizedBox(height: 16),
              ],
              Text(text, textAlign: TextAlign.center),
              if (button case (final name, final onPressed)?) ...[
                const SizedBox(height: 16),
                FilledButton(onPressed: onPressed, child: Text(name)),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  /// Replies whose other side is shown: the translation, or the original in a
  /// chat that translates everything.
  final _turned = <int>{};

  /// What was tried already, so a failure isn't repeated forever.
  final _tried = <String>{};

  bool get _translatesAll =>
      _app.store.chatSettings(widget.chatId)['translates'] == true;

  String? _translationShown(Message message) =>
      message.fromUser || _turned.contains(message.id) == _translatesAll
      ? null
      : _chat.translationOf(message, _app.language);

  Future<void> _translate(Message message) async {
    if (await _chat.translate(message, _app.language) &&
        !_translatesAll &&
        mounted) {
      setState(() => _turned.add(message.id));
    }
  }

  void _translateLast() {
    if (!_translatesAll ||
        _waitsFor != null ||
        _chat.busy ||
        _chat.translating != null) {
      return;
    }
    final last = _chat.messages.lastOrNull;
    if (last == null || last.fromUser) return;
    if (_chat.translationOf(last, _app.language) != null) return;
    if (_tried.add('${_app.language} ${last.reply}')) _translate(last);
  }

  void _changed() {
    // Follows new text only when the user is already at the bottom.
    final follow = !_scroll.hasClients || _scroll.position.extentAfter < 40;
    setState(() {});
    _prepare();
    _translateLast();
    if (follow) _toBottom();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  void _send() {
    final parts = _text.parts;
    if (_working || parts.isEmpty && _files.isEmpty) return;
    if (_chat.send(parts, files: [..._files])) {
      _text.clear();
      _files.clear();
      _toBottom();
    }
  }

  void _options(Message message) {
    if (_working) return;
    showChoices(context, [
      (
        icon: Icons.copy,
        name: 'Copy',
        action: () => Clipboard.setData(
          ClipboardData(text: _translationShown(message) ?? message.plainText),
        ),
      ),
      if (!message.fromUser)
        if (_chat.translationOf(message, _app.language) == null)
          (
            icon: Icons.translate,
            name: 'Translate into ${_app.language}',
            action: () => _translate(message),
          )
        else
          (
            icon: Icons.translate,
            name: _translationShown(message) == null
                ? 'Show the translation'
                : 'Show the original',
            action: () => setState(
              () => _turned.remove(message.id) || _turned.add(message.id),
            ),
          ),
      (
        icon: Icons.edit_outlined,
        name: 'Edit',
        action: () => showDialog<void>(
          context: context,
          builder: (_) => _EditDialog(chat: _chat, message: message),
        ),
      ),
      (
        icon: Icons.call_split,
        name: 'Branch from here',
        action: () {
          final branch = _app.copyChat(widget.chatId, upTo: message.id);
          Navigator.pushReplacement(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  ChatScreen(chatId: branch, characterId: widget.characterId),
            ),
          );
        },
      ),
      (
        icon: Icons.bookmark_add_outlined,
        name: 'Save here',
        action: () => _save(upTo: message.id),
      ),
      (
        icon: Icons.delete_outline,
        name: 'Delete',
        action: () => _chat.delete(message),
      ),
    ]);
  }

  static String _named(LastChange? change) => switch (change) {
    LastChange.sent => 'your last message',
    LastChange.reply => 'the last reply',
    LastChange.reroll => 'the reroll',
    LastChange.longer => 'the longer reply',
    LastChange.version => 'the switch to another version',
    LastChange.edit => 'the edit',
    LastChange.format => 'the change of format',
    LastChange.delete => 'the delete',
    null => 'the last change',
  };

  /// A phone never shows what the button is called, so this says it.
  void _undo() {
    final what = _named(_chat.lastChange);
    _chat.undo();
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final shown = _undid = messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 140),
        content: Text('Undid $what'),
      ),
    );
    shown.closed.then((_) {
      if (_undid == shown) _undid = null;
    });
  }

  /// Closed with the chat, so it never covers the next one.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _undid;

  /// Saves without asking anything. The name can come later.
  void _save({int? upTo}) {
    final id = _app.saveChat(widget.chatId, upTo: upTo);
    String name() => _app.store
        .saves(widget.characterId)
        .firstWhere((save) => save.id == id)
        .name;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          persist: false,
          // Above the text box, which stays usable.
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 140),
          content: Text('Saved as “${name()}”'),
          action: SnackBarAction(
            label: 'Rename',
            onPressed: () async {
              if (!mounted) return;
              final text = await askForText(
                context,
                title: 'Name this save',
                value: name(),
              );
              if (text != null && text.isNotEmpty) _app.renameSave(id, text);
            },
          ),
        ),
      );
  }

  void _press(QuickButton button) {
    if (!button.sends) {
      setState(() => _text.load([..._text.parts, ...button.parts]));
    } else if (_chat.send(button.parts)) {
      _toBottom();
    }
  }

  Future<void> _attach({required bool pictures}) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await pickFiles(
      context,
      label: pictures ? 'Pictures' : 'Documents',
      endings: pictures
          ? ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp']
          : ['txt', 'md', 'docx', 'json', 'csv', 'html', 'xml', 'log'],
      types: pictures
          ? ['image/*']
          : [
              'text/*',
              'application/json',
              'application/vnd.openxmlformats-officedocument'
                  '.wordprocessingml.document',
            ],
      several: true,
    );
    for (final file in picked) {
      try {
        final ready = pictures
            ? NewFile.picture(file.name, await preparePicture(file.bytes))
            : NewFile.document(file.name, documentText(file.name, file.bytes));
        if (mounted) setState(() => _files.add(ready));
      } on FileException catch (error) {
        messenger.showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  void _tools() {
    final replied = _chat.messages.isNotEmpty && !_chat.messages.last.fromUser;
    showChoices(context, [
      (
        icon: Icons.auto_awesome_outlined,
        name: 'Write my next message',
        action: _suggest,
      ),
      if (replied)
        (
          icon: Icons.keyboard_double_arrow_right,
          name: 'Continue their reply',
          action: _chat.continueReply,
        ),
      (
        icon: Icons.image_outlined,
        name: 'Show a picture',
        action: () => _attach(pictures: true),
      ),
      (
        icon: Icons.description_outlined,
        name: 'Share a document',
        action: () => _attach(pictures: false),
      ),
      (
        icon: Icons.push_pin_outlined,
        name: 'Something to keep in mind',
        action: _editNote,
      ),
      (
        icon: Icons.restart_alt,
        name: 'Start over in a new chat',
        action: () {
          final again = _app.startOver(widget.chatId, widget.characterId);
          Navigator.pushReplacement(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  ChatScreen(chatId: again, characterId: widget.characterId),
            ),
          );
        },
      ),
    ]);
  }

  /// Adds a message to the text box to look over. It's never sent by itself.
  void _suggest() {
    final typed = _text.parts;
    void done([Object? error]) {
      if (!mounted) return;
      setState(() => _suggesting = null);
      if (error == null) return;
      _text.load(typed);
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(
            error is ModelException
                ? error.message
                : "That didn't work. Try again.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }

    setState(() {
      _suggesting = _chat.suggest().listen(
        (text) => _text.load([...typed, ...partsFromText(text)]),
        onError: done,
        onDone: done,
        cancelOnError: true,
      );
    });
  }

  Future<void> _editNote() async {
    final note = await askForText(
      context,
      title: 'Keep in mind',
      value: _app.store.chatNote(widget.chatId),
      hint: 'For example: keep replies short. It is winter.',
      lines: 4,
    );
    if (note == null) return;
    _app.store.setChatNote(widget.chatId, note);
    if (mounted) setState(() {});
  }

  bool get _working => _chat.busy || _suggesting != null;

  void _stop() {
    unawaited(_suggesting?.cancel());
    setState(() => _suggesting = null);
    if (_chat.busy) _chat.stop();
  }

  Widget _bubble(Message message) {
    final last = message.id == _chat.messages.last.id;
    // While rerolling, the new version is shown in place of the old one.
    final rewriting = _chat.rewriting == message.id;
    return Column(
      crossAxisAlignment: message.fromUser
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (_app.look.showThinking && !message.fromUser)
          _Thinking(rewriting ? _chat.thinking : _chat.thinkingOf(message)),
        _Bubble(
          fromUser: message.fromUser,
          onOptions: _working ? null : () => _options(message),
          hasOptions: true,
          child: rewriting
              ? _Reply(_chat.shown(_chat.draft!, mine: false))
              : message.fromUser
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (message.files.isNotEmpty) SentFiles(message.files),
                    if (message.parts.isNotEmpty)
                      _UserText([
                        for (final part in message.parts)
                          MessagePart(
                            part.kind,
                            _chat.shown(part.text, mine: true),
                          ),
                      ]),
                  ],
                )
              : _Reply(
                  _translationShown(message) ??
                      _chat.shown(message.reply, mine: false),
                ),
        ),
        if (_chat.translating == message.id)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 0, 4),
            child: Text('Translating…'),
          ),
        if (last && !message.fromUser && !_working) _versions(message),
      ],
    );
  }

  Widget _versions(Message message) => Padding(
    padding: const EdgeInsets.only(left: 8, bottom: 4),
    child: _Lifted(
      shape: BorderRadius.circular(24),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xC0000000),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.versions.length > 1) ...[
              IconButton(
                tooltip: 'Earlier version',
                icon: const Icon(Icons.chevron_left),
                onPressed: message.active == 0
                    ? null
                    : () => _chat.showVersion(message, message.active - 1),
              ),
              Text('${message.active + 1} / ${message.versions.length}'),
              IconButton(
                tooltip: 'Later version',
                icon: const Icon(Icons.chevron_right),
                onPressed: message.active == message.versions.length - 1
                    ? null
                    : () => _chat.showVersion(message, message.active + 1),
              ),
            ],
            IconButton(
              tooltip: 'Reroll',
              icon: const Icon(Icons.refresh),
              onPressed: _chat.reroll,
            ),
            IconButton(
              tooltip: 'Continue',
              icon: const Icon(Icons.keyboard_double_arrow_right),
              onPressed: _chat.continueReply,
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final old = <Message>[];
    final recent = <Message>[];
    for (final message in _chat.messages) {
      (message.id <= _lastOld ? old : recent).add(message);
    }
    final waits = _waitsFor != null || _chat.sorting != null;
    final look = _app.look;
    final side = look.showArt && _isWide(context)
        ? MediaQuery.sizeOf(context).width * 0.38
        : 0.0;
    return Scaffold(
      extendBodyBehindAppBar: true,
      endDrawer: _ChatPanel(
        chat: _chat,
        characterId: widget.characterId,
        onNote: _editNote,
      ),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(_chat.card.name),
        actions: [
          IconButton(
            tooltip: 'Undo ${_named(_chat.lastChange)}',
            icon: const Icon(Icons.undo),
            onPressed: _chat.canUndo && !waits ? _undo : null,
          ),
          IconButton(
            tooltip: 'Save',
            icon: const Icon(Icons.bookmark_add_outlined),
            onPressed: _working || waits || _chat.messages.isEmpty
                ? null
                : _save,
          ),
          Builder(
            builder: (context) => IconButton(
              tooltip: 'Chat settings',
              icon: const Icon(Icons.tune),
              onPressed: Scaffold.of(context).openEndDrawer,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (side > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: side,
                height: double.infinity,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (area) => const LinearGradient(
                    stops: [0.7, 1],
                    colors: [Colors.black, Colors.transparent],
                  ).createShader(area),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CharacterArt(card: _chat.card, letterSize: 180),
                      const _DarkEdges(),
                    ],
                  ),
                ),
              ),
            )
          else if (look.showArt) ...[
            CharacterArt(card: _chat.card, letterSize: 180),
            // The face stays clear, and the words get the darker part.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.15, 0.7],
                  colors: [
                    Colors.black.withValues(alpha: look.dim * 0.6),
                    Colors.black.withValues(
                      alpha: (look.dim + 0.25).clamp(0, 1),
                    ),
                  ],
                ),
              ),
            ),
            const _DarkEdges(),
          ],
          Padding(
            padding: EdgeInsets.only(left: side),
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: waits
                      ? _waiting()
                      : Column(
                          children: [
                            Expanded(
                              // Old messages grow up from the middle and new ones
                              // grow down, so a reply never moves what's being read.
                              child: CustomScrollView(
                                controller: _scroll,
                                center: _newest,
                                anchor: 1,
                                slivers: [
                                  SliverList.builder(
                                    itemCount: old.length,
                                    itemBuilder: (_, index) =>
                                        _bubble(old[old.length - 1 - index]),
                                  ),
                                  SliverToBoxAdapter(
                                    key: _newest,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        for (final message in recent)
                                          _bubble(message),
                                        if (_chat.busy &&
                                            _chat.rewriting == null) ...[
                                          if (look.showThinking)
                                            _Thinking(_chat.thinking),
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: _Bubble(
                                              fromUser: false,
                                              child: _Reply(
                                                _chat.shown(
                                                  _chat.draft!,
                                                  mine: false,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_chat.problem != null || _chat.awaitingReply)
                              _notice(),
                            if (_offers && _chat.unsorted.isNotEmpty) _offer(),
                            _composer(),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notice() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: _Lifted(
      shape: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        decoration: BoxDecoration(
          color: const Color(0xF0000000),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(child: Text(_chat.problem ?? 'No reply yet.')),
            if (_app.connection == null)
              TextButton(
                onPressed: () => openConnect(context),
                child: const Text('Connect'),
              )
            else if (_chat.awaitingReply)
              TextButton(
                onPressed: _chat.retry,
                child: const Text('Get a reply'),
              ),
            if (_chat.problem != null)
              IconButton(
                tooltip: 'Dismiss',
                icon: const Icon(Icons.close),
                onPressed: _chat.dismissProblem,
              ),
          ],
        ),
      ),
    ),
  );

  Widget _composer() => Padding(
    padding: const EdgeInsets.all(8),
    child: _Lifted(
      shape: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xEB0E1218),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          children: [
            if (_files.isNotEmpty)
              WaitingFiles(
                files: _files,
                onRemove: (file) => setState(() => _files.remove(file)),
              ),
            if (_app.quickButtons.isNotEmpty)
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final button in _app.quickButtons)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(button.name),
                          onPressed: _working ? null : () => _press(button),
                        ),
                      ),
                  ],
                ),
              ),
            KindButtons(controller: _text),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'More',
                  icon: const Icon(Icons.add),
                  onPressed: _working ? null : _tools,
                ),
                Expanded(
                  child: CallbackShortcuts(
                    bindings: {
                      for (final (index, key) in const [
                        LogicalKeyboardKey.digit1,
                        LogicalKeyboardKey.digit2,
                        LogicalKeyboardKey.digit3,
                        LogicalKeyboardKey.digit4,
                      ].indexed)
                        SingleActivator(key, control: true): () =>
                            _text.pick(PartKind.values[index]),
                      // On a computer Enter sends and Shift+Enter is a new line.
                      if (Theme.of(context).platform == TargetPlatform.windows)
                        const SingleActivator(LogicalKeyboardKey.enter): _send,
                    },
                    child: ListenableBuilder(
                      listenable: _text,
                      builder: (context, _) => TextField(
                        controller: _text,
                        readOnly: _suggesting != null,
                        minLines: 1,
                        maxLines: 6,
                        textCapitalization: TextCapitalization.sentences,
                        cursorColor: _text.current.color,
                        decoration: InputDecoration(
                          hintText: switch (_text.current) {
                            PartKind.speech => 'Say something',
                            PartKind.action => 'Do something',
                            PartKind.thought =>
                              'Think it. They never see this.',
                            PartKind.direction => 'Guide the scene',
                          },
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _working
                    ? IconButton.filled(
                        tooltip: 'Stop',
                        icon: const Icon(Icons.stop),
                        onPressed: _stop,
                      )
                    : IconButton.filled(
                        tooltip: 'Send',
                        icon: const Icon(Icons.send),
                        onPressed: _send,
                      ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// On a wide window the art stands beside the story instead of behind it.
bool _isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

/// Lifts part of the chat off the art with a soft shadow.
class _Lifted extends StatelessWidget {
  const _Lifted({required this.shape, required this.child});

  final BorderRadius shape;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final overArt = AppScope.of(context).look.showArt && !_isWide(context);
    return CustomPaint(painter: overArt ? _Shadow(shape) : null, child: child);
  }
}

/// A shadow with its own shape cut out, so the art still shows through a
/// bubble. BlurStyle.outer should do this, but it leaves a dark box inside
/// large shapes.
class _Shadow extends CustomPainter {
  const _Shadow(this.shape);

  final BorderRadius shape;

  @override
  void paint(Canvas canvas, Size size) {
    final area = shape.toRRect(Offset.zero & size);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(area.outerRect.inflate(40))
          ..addRRect(area),
      )
      ..drawRRect(
        area.shift(const Offset(0, 3)),
        Paint()
          ..color = const Color(0xB3000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Shadow old) => old.shape != shape;
}

/// Darkens the top and bottom of the art, so the name and buttons can be read
/// on any picture, however little the user darkens the rest.
class _DarkEdges extends StatelessWidget {
  const _DarkEdges();

  static const _dark = Color(0xA6000000);
  static const _clear = Color(0x00000000);

  @override
  Widget build(BuildContext context) {
    // Includes the bar with the name.
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        // Stays dark behind the whole bar and fades out below it.
        Align(
          alignment: Alignment.topCenter,
          child: _fade(
            top + 72,
            const [_dark, _dark, _clear],
            [0, top / (top + 72), 1],
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: _fade(200, const [_clear, _dark], const [0, 1]),
        ),
      ],
    );
  }

  Widget _fade(double height, List<Color> colors, List<double> stops) =>
      Container(
        height: height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
            stops: stops,
          ),
        ),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.fromUser,
    required this.child,
    this.onOptions,
    this.hasOptions = false,
  });

  final bool fromUser;
  final Widget child;
  final VoidCallback? onOptions;

  /// Whether it has a button for them, which is off while a reply is written.
  final bool hasOptions;

  /// The corner nearest the speaker is sharper.
  BorderRadius get _shape => BorderRadius.circular(20).copyWith(
    bottomLeft: fromUser ? null : const Radius.circular(6),
    bottomRight: fromUser ? const Radius.circular(6) : null,
  );

  @override
  Widget build(BuildContext context) {
    final bubble = _Lifted(
      shape: _shape,
      child: Material(
        color: fromUser
            ? ChatColors.of(context).mine
            : ChatColors.of(context).theirs,
        borderRadius: _shape,
        child: InkWell(
          borderRadius: _shape,
          // The button is the one stop for a keyboard.
          canRequestFocus: false,
          onLongPress: onOptions,
          onSecondaryTap: onOptions,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: child,
          ),
        ),
      ),
    );
    // As wide as the gap it sits in, so bubbles keep their size.
    final side = SizedBox(
      width: 40,
      child: hasOptions
          ? IconButton(
              tooltip: 'Message options',
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.more_vert,
                size: 20,
                // Keeps it visible on any picture.
                shadows: [Shadow(blurRadius: 6), Shadow(blurRadius: 2)],
              ),
              onPressed: onOptions,
            )
          : null,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(fromUser ? 0 : 8, 4, fromUser ? 8 : 0, 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        // A long message is read, and left, at its end.
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (fromUser) side,
          Flexible(child: bubble),
          if (!fromUser) side,
        ],
      ),
    );
  }
}

/// What the model thought before a reply, closed until it's tapped.
class _Thinking extends StatefulWidget {
  const _Thinking(this.text);

  final String text;

  @override
  State<_Thinking> createState() => _ThinkingState();
}

class _ThinkingState extends State<_Thinking> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (widget.text.isEmpty) return const SizedBox();
    final shape = BorderRadius.circular(16);
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 40, 4),
        child: _Lifted(
          shape: shape,
          child: Material(
            color: const Color(0xD90B0E13),
            borderRadius: shape,
            child: InkWell(
              borderRadius: shape,
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.psychology_outlined, size: 20),
                        const SizedBox(width: 8),
                        const Flexible(child: Text("The model's thinking")),
                        Icon(_open ? Icons.expand_less : Icons.expand_more),
                      ],
                    ),
                    if (_open)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SelectableText(
                          widget.text,
                          style: TextStyle(
                            height: 1.45,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UserText extends StatelessWidget {
  const _UserText(this.parts);

  final List<MessagePart> parts;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      style: _storyStyle(context),
      children: [
        for (final (index, part) in parts.indexed)
          TextSpan(
            text: index == 0 ? part.text : ' ${part.text}',
            style: ChatColors.of(context).style(part.kind, mine: true),
          ),
      ],
    ),
  );
}

/// A character's words. *Actions* are colored like the user's own.
class _Reply extends StatelessWidget {
  const _Reply(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) {
      return Semantics(
        label: 'Writing',
        child: const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return Text.rich(
      TextSpan(
        style: _storyStyle(context),
        children: [
          for (final (kind, piece) in kindsIn(text))
            TextSpan(
              text: piece,
              style: ChatColors.of(context).style(kind, mine: false),
            ),
        ],
      ),
    );
  }
}

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.chat, required this.message});

  final ChatSession chat;
  final Message message;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _parts = KindController(widget.message.parts);
  late final _reply = TextEditingController(
    text: widget.message.fromUser ? '' : widget.message.reply,
  );

  @override
  void dispose() {
    _parts.dispose();
    _reply.dispose();
    super.dispose();
  }

  void _save() {
    final saved = widget.message.fromUser
        ? widget.chat.editUser(widget.message, _parts.parts)
        : widget.chat.editReply(widget.message, _reply.text);
    // When it's turned away, the reason is in the chat behind.
    if (saved || widget.chat.problem != null) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit message'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.message.fromUser) ...[
              KindButtons(controller: _parts),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: widget.message.fromUser ? _parts : _reply,
              autofocus: true,
              maxLines: null,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}

TextStyle _storyStyle(BuildContext context) => TextStyle(
  fontFamily: ChatColors.of(context).font,
  fontSize: AppScope.of(context).look.storySize,
  height: 1.55,
);

/// Everything about this one chat, from the button at the top right.
class _ChatPanel extends StatelessWidget {
  const _ChatPanel({
    required this.chat,
    required this.characterId,
    required this.onNote,
  });

  final ChatSession chat;
  final int characterId;
  final VoidCallback onNote;

  String _remembers(AppModel app) {
    final here = chat.moments.length;
    final before = chat.brought.length;
    return here + before == 0
        ? 'Nothing yet'
        : '$here from this chat, $before from a save';
  }

  void _pickModel(BuildContext context, AppModel app) {
    if (app.models.isEmpty) {
      openConnect(context);
      return;
    }
    _pick(
      context,
      app,
      'model',
      same: app.connection!.model,
      options: [
        for (final model in app.models)
          (model.id, '${model.model}, ${model.address.host}'),
      ],
      all: ('All models', () => openModels(context)),
    );
  }

  void _pickPreset(BuildContext context, AppModel app) => app.presets.isEmpty
      ? openPresets(context)
      : _pick(
          context,
          app,
          'preset',
          same: app.preset?.name ?? 'none',
          options: [
            ('none', 'None'),
            for (final preset in app.presets) (preset.id, preset.name),
          ],
          all: ('All presets', () => openPresets(context)),
        );

  /// Lets this chat use something else than the rest of the app.
  void _pick(
    BuildContext context,
    AppModel app,
    String setting, {
    required String same,
    required List<(String, String)> options,
    required (String, VoidCallback) all,
  }) {
    final picked = app.store.chatSettings(chat.chatId)[setting];
    final own = options.any((option) => option.$1 == picked);
    void pick(String? id) => app.setChatSetting(chat.chatId, setting, id);
    IconData mark(bool on) =>
        on ? Icons.radio_button_checked : Icons.radio_button_off;
    showChoices(context, [
      (
        icon: mark(!own),
        name: 'Same as the app ($same)',
        action: () => pick(null),
      ),
      for (final (id, name) in options)
        (icon: mark(id == picked), name: name, action: () => pick(id)),
      (icon: Icons.settings_outlined, name: all.$1, action: all.$2),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final note = app.store.chatNote(chat.chatId);
    final now = chat.now;
    final heading = Theme.of(context).textTheme.titleLarge;
    const sides = EdgeInsets.symmetric(horizontal: 20);
    return Drawer(
      width: 340,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 20),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('The story', style: heading),
            ),
            ListTile(
              contentPadding: sides,
              leading: const Icon(Icons.push_pin_outlined),
              title: const Text('Keep in mind'),
              subtitle: Text(
                note.isEmpty ? 'Nothing yet' : note,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: onNote,
            ),
            ListTile(
              contentPadding: sides,
              leading: const Icon(Icons.auto_stories_outlined),
              title: Text('What ${chat.card.name} remembers'),
              subtitle: Text(_remembers(app)),
              onTap: () => openMemory(context, chat.chatId, characterId),
            ),
            if (chat.card.lorebook.length + chat.lore().length case final all
                when all > 0)
              ListTile(
                contentPadding: sides,
                leading: const Icon(Icons.menu_book_outlined),
                title: const Text('Lore in the last reply'),
                subtitle: Text(
                  chat.usedLore.isEmpty
                      ? 'None of $all'
                      : chat.usedLore.map((entry) => entry.name).join(', '),
                ),
                onTap: () => openLorebooks(context, character: characterId),
              ),
            if (now.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                child: Text('Right now', style: heading),
              ),
              FactList(now, card: chat.card),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
              child: Text('This chat', style: heading),
            ),
            ListTile(
              contentPadding: sides,
              leading: const Icon(Icons.memory),
              title: const Text('Model'),
              subtitle: Text(
                app.connectionFor(chat.chatId)?.model ?? 'Not connected',
              ),
              onTap: () => _pickModel(context, app),
            ),
            ListTile(
              contentPadding: sides,
              leading: const Icon(Icons.edit_note),
              title: const Text('Preset'),
              subtitle: Text(app.presetFor(chat.chatId)?.name ?? 'None'),
              onTap: () => _pickPreset(context, app),
            ),
            ListTile(
              contentPadding: sides,
              leading: const Icon(Icons.palette_outlined),
              title: const Text('Theme'),
              subtitle: Text(app.themeFor(chat.chatId).name),
              onTap: () => _pick(
                context,
                app,
                'theme',
                same: app.theme.name,
                options: [
                  for (final look in [...ChatLook.builtIn, ...app.themes])
                    (look.id, look.name),
                ],
                all: ('All themes', () => openThemes(context)),
              ),
            ),
            if (chat.messages.length > 1 && chat.unsorted.isNotEmpty)
              ListTile(
                contentPadding: sides,
                leading: const Icon(Icons.format_color_text),
                title: const Text("Convert to the app's format"),
                subtitle: const Text('Changes the colors, never the words'),
                onTap: chat.busy
                    ? null
                    : () {
                        Scaffold.of(context).closeEndDrawer();
                        chat.sortReplies();
                      },
              ),
            SwitchListTile(
              contentPadding: sides,
              secondary: const Icon(Icons.translate),
              title: const Text('Translate every reply'),
              subtitle: Text('Into ${app.language}'),
              value: app.store.chatSettings(chat.chatId)['translates'] == true,
              onChanged: (value) => app.setChatSetting(
                chat.chatId,
                'translates',
                value ? true : null,
              ),
            ),
            ListTile(
              contentPadding: sides,
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('Behind each reply'),
              subtitle: Text(switch (chat.working) {
                final job? => 'Working on it: ${job.title.toLowerCase()}',
                null => 'What the model was given, and what changed',
              }),
              onTap: () {
                final theme = Theme.of(context);
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => TurnLogScreen(chat: chat, theme: theme),
                  ),
                );
              },
            ),
            ListTile(
              contentPadding: sides,
              leading: const Icon(Icons.insights),
              title: const Text('Statistics'),
              subtitle: const Text('What you wrote together'),
              onTap: () => openStats(context, chat: chat.chatId),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
              child: Text('Every chat', style: heading),
            ),
            ListTile(
              contentPadding: sides,
              leading: const Icon(Icons.person_outline),
              title: const Text('You are'),
              subtitle: Text(
                app.persona.name.isEmpty ? 'No name yet' : app.persona.name,
              ),
              onTap: () => openPersonas(context),
            ),
            const LookControls(),
            ListTile(
              contentPadding: sides,
              title: const Text('Translate into'),
              subtitle: Text(app.language),
              onTap: () => showChoices(context, [
                for (final language in languages.values)
                  (
                    icon: language == app.language
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    name: language,
                    action: () => app.language = language,
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            ReplyControls(
              now: app.repliesFor(chat.chatId),
              onChange: (value) => app.changeReplies(chat.chatId, value),
            ),
            const ModelJobControls(),
          ],
        ),
      ),
    );
  }
}
