import 'dart:async';

import 'package:engine/engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../widgets/common.dart';
import '../widgets/kinds.dart';
import 'connect_screen.dart';

Future<void> openChat(BuildContext context, int chatId, int characterId) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(chatId: chatId, characterId: characterId),
      ),
    );

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    required this.chatId,
    required this.characterId,
    super.key,
  });

  final int chatId;
  final int characterId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const _newest = ValueKey('newest');

  final _text = KindController();
  final _scroll = ScrollController();
  ChatSession? _open;
  late AppModel _app;

  /// Messages up to this one were here when the chat opened.
  int _lastOld = 0;

  ChatSession get _chat => _open!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = AppScope.of(context);
    if (_open != null) return;
    final chat = _open = ChatSession(
      store: _app.store,
      chatId: widget.chatId,
      card: _app.card(widget.characterId),
      connection: () => _app.connection,
      userName: () => _app.userName,
      client: _app.client,
    );
    if (chat.messages.isNotEmpty) _lastOld = chat.messages.last.id;
    chat.onChange = _changed;
  }

  @override
  void dispose() {
    _open?.close();
    // Refreshes the chat list once this screen is gone.
    scheduleMicrotask(_app.chatChanged);
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    // Follows new text only when the user is already at the bottom.
    final follow = !_scroll.hasClients || _scroll.position.extentAfter < 40;
    setState(() {});
    if (follow) _toBottom();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  void _send() {
    final parts = _text.parts;
    if (_chat.busy || parts.isEmpty) return;
    if (_chat.send(parts)) {
      _text.clear();
      _toBottom();
    }
  }

  Future<void> _options(Message message) async {
    if (_chat.busy) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (name, icon) in const [
              ('Copy', Icons.copy),
              ('Edit', Icons.edit_outlined),
              ('Delete', Icons.delete_outline),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(name),
                onTap: () => Navigator.pop(context, name),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'Copy':
        await Clipboard.setData(ClipboardData(text: message.plainText));
      case 'Edit':
        await showDialog<void>(
          context: context,
          builder: (_) => _EditDialog(chat: _chat, message: message),
        );
      case 'Delete':
        _chat.delete(message);
    }
  }

  Widget _bubble(Message message) {
    final last = message.id == _chat.messages.last.id;
    // While rerolling, the new version is shown in place of the old one.
    final rewriting = _chat.rerolling == message.id;
    return Column(
      crossAxisAlignment: message.fromUser
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        _Bubble(
          fromUser: message.fromUser,
          onOptions: () => _options(message),
          child: rewriting
              ? _Reply(_chat.draft!)
              : message.fromUser
              ? _UserText(message.parts)
              : _Reply(fillNames(message.reply, _chat.card.name, _userName)),
        ),
        if (last && !message.fromUser && !_chat.busy) _versions(message),
      ],
    );
  }

  String get _userName => _app.userName.isEmpty ? 'you' : _app.userName;

  Widget _versions(Message message) => Container(
    margin: const EdgeInsets.only(left: 8, bottom: 4),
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
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final old = <Message>[];
    final recent = <Message>[];
    for (final message in _chat.messages) {
      (message.id <= _lastOld ? old : recent).add(message);
    }
    // The art is behind everything, so the chat is always dark.
    return Theme(
      data: ThemeData.dark(),
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.black54,
          title: Text(_chat.card.name),
          actions: [
            IconButton(
              tooltip: 'Undo the last change',
              icon: const Icon(Icons.undo),
              onPressed: _chat.canUndo ? _chat.undo : null,
            ),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            CharacterArt(card: _chat.card, letterSize: 120),
            const ColoredBox(color: Color(0x66000000)),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Column(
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final message in recent)
                                    _bubble(message),
                                  if (_chat.busy && _chat.rerolling == null)
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: _Bubble(
                                        fromUser: false,
                                        child: _Reply(_chat.draft!),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_chat.problem != null || _chat.awaitingReply)
                        _notice(),
                      _composer(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _notice() => Container(
    color: Colors.black87,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(_chat.problem ?? 'No reply yet.')),
        if (_app.connection == null)
          TextButton(
            onPressed: () => openConnect(context),
            child: const Text('Connect'),
          )
        else if (_chat.awaitingReply)
          TextButton(onPressed: _chat.retry, child: const Text('Get a reply')),
        if (_chat.problem != null)
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close),
            onPressed: _chat.dismissProblem,
          ),
      ],
    ),
  );

  Widget _composer() => Container(
    color: const Color(0xCC000000),
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
    child: Column(
      children: [
        KindButtons(controller: _text),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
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
                    minLines: 1,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    cursorColor: _text.current.color,
                    decoration: InputDecoration(
                      hintText: switch (_text.current) {
                        PartKind.speech => 'Say something',
                        PartKind.action => 'Do something',
                        PartKind.thought => 'Think it. They never see this.',
                        PartKind.direction => 'Guide the scene',
                      },
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _chat.busy
                ? IconButton.filled(
                    tooltip: 'Stop',
                    icon: const Icon(Icons.stop),
                    onPressed: _chat.stop,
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
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.fromUser, required this.child, this.onOptions});

  final bool fromUser;
  final Widget child;
  final VoidCallback? onOptions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(fromUser ? 40 : 8, 4, fromUser ? 8 : 40, 4),
    child: Material(
      color: fromUser ? const Color(0xD0202A38) : const Color(0xC0000000),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onLongPress: onOptions,
        onSecondaryTap: onOptions,
        child: Padding(padding: const EdgeInsets.all(12), child: child),
      ),
    ),
  );
}

class _UserText extends StatelessWidget {
  const _UserText(this.parts);

  final List<MessagePart> parts;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      style: const TextStyle(fontSize: 16, height: 1.4),
      children: [
        for (final (index, part) in parts.indexed)
          TextSpan(
            text: index == 0 ? part.text : ' ${part.text}',
            style: part.kind.style,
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
    final pieces = text.split('*');
    return Text.rich(
      TextSpan(
        style: const TextStyle(fontSize: 16, height: 1.4, color: Colors.white),
        children: [
          for (final (index, piece) in pieces.indexed)
            TextSpan(
              text: piece,
              style: index.isOdd ? PartKind.action.style : null,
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
  Widget build(BuildContext context) => Theme(
    data: ThemeData.dark(),
    child: AlertDialog(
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
                decoration: const InputDecoration(border: OutlineInputBorder()),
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
    ),
  );
}
