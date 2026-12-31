import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../look.dart';
import '../widgets/common.dart';

Future<void> openMemory(BuildContext context, int chatId, int characterId) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MemoryScreen(chatId: chatId, characterId: characterId),
      ),
    );

/// A chat's name, or how it ended when it has none.
String chatLabel(ChatInfo chat) => chat.title.isNotEmpty
    ? chat.title
    : chat.preview.isEmpty
    ? 'Untitled chat'
    : '“${chat.preview.replaceAll('*', '').replaceAll(RegExp(r'\s+'), ' ').trim()}”';

/// What the character remembers in one chat, from this one and those before.
class MemoryScreen extends StatelessWidget {
  const MemoryScreen({
    required this.chatId,
    required this.characterId,
    super.key,
  });

  final int chatId;
  final int characterId;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final card = app.card(characterId);
    final chats = {
      for (final chat in app.store.chats())
        if (chat.characterId == characterId) chat.id: chat,
    };
    final earlier = app.store.earlierChats(chatId);
    return Theme(
      data: chatTheme(app.colorsOf(characterId)),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text('What ${card.name} remembers')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      leading: const Icon(Icons.history),
                      title: const Text('Carries on from'),
                      subtitle: Text(
                        !app.remembersEarlier
                            ? 'Nothing, because remembering earlier chats is '
                                  'off in Settings'
                            : earlier.isEmpty
                            ? 'Nothing, this is a fresh start'
                            : chatLabel(chats[earlier.first]!),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: app.remembersEarlier
                          ? () => _choose(context, app, chats)
                          : null,
                    ),
                    ..._from(context, app, chatId, 'This chat'),
                    if (app.remembersEarlier)
                      for (final id in earlier)
                        ..._from(context, app, id, chatLabel(chats[id]!)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _choose(BuildContext context, AppModel app, Map<int, ChatInfo> chats) {
    final now = app.store.earlierChats(chatId).firstOrNull;
    IconData mark(int? id) =>
        id == now ? Icons.radio_button_checked : Icons.radio_button_off;
    showChoices(context, [
      for (final chat in chats.values)
        // A chat can't come before itself.
        if (chat.id != chatId &&
            !app.store.earlierChats(chat.id).contains(chatId))
          (
            icon: mark(chat.id),
            name: chatLabel(chat),
            action: () => app.setRemembered(chatId, chat.id),
          ),
      (
        icon: mark(null),
        name: 'Nothing, a fresh start',
        action: () => app.setRemembered(chatId, null),
      ),
    ]);
  }

  List<Widget> _from(
    BuildContext context,
    AppModel app,
    int chat,
    String title,
  ) {
    final moments = momentsIn(
      app.store.messages(chat),
      app.store.moments(chat),
    );

    /// Changes a moment, adds one, or removes it when left empty.
    Future<void> edit(Moment? old) async {
      final text = await askForText(
        context,
        title: 'Remember this',
        value: old?.text ?? '',
        hint: old == null
            ? 'For example: Sam promised Mara a new boat.'
            : 'Empty makes them forget it',
        lines: 3,
      );
      if (text == null || text == old?.text) return;
      app.changeMoment(chat, old, text);
    }

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Add something to $title',
              icon: const Icon(Icons.add),
              onPressed: () => edit(null),
            ),
          ],
        ),
      ),
      if (moments.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Nothing worth remembering yet',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      for (final moment in moments)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(moment.text),
          onTap: () => edit(moment),
        ),
    ];
  }
}
