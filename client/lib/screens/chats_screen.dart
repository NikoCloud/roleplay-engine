import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../look.dart';
import '../widgets/common.dart';
import 'chat_screen.dart';

class ChatsScreen extends StatelessWidget {
  const ChatsScreen({
    required this.onConnect,
    required this.onCharacters,
    super.key,
  });

  final VoidCallback onConnect;
  final VoidCallback onCharacters;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final chats = app.store.chats();
    if (chats.isEmpty) return _welcome(context, app.connection != null);
    final latest = chats.first;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const ScreenTitle('Chats'),
            if (app.connection == null)
              ListTile(
                leading: const Icon(Icons.power_off_outlined),
                title: const Text('No model connected'),
                trailing: const Icon(Icons.chevron_right),
                onTap: onConnect,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                height: 260,
                child: ArtCard(
                  card: app.card(latest.characterId),
                  letterSize: 120,
                  onTap: () => openChat(context, latest.id, latest.characterId),
                  onOptions: () => _options(context, latest),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _titleOf(latest),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(color: Colors.white),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _previewOf(app, latest),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: storyFont,
                                color: Color(0xE6FFFFFF),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Options for ${_titleOf(latest)}',
                        color: Colors.white,
                        icon: const Icon(Icons.more_vert),
                        onPressed: () => _options(context, latest),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final chat in chats.skip(1))
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
                leading: CharacterFace(card: app.card(chat.characterId)),
                title: Row(
                  children: [
                    if (chat.pinned)
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.push_pin,
                          size: 16,
                          semanticLabel: 'Pinned',
                        ),
                      ),
                    Flexible(
                      child: Text(
                        _titleOf(chat),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  _previewOf(app, chat),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Options for ${_titleOf(chat)}',
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => _options(context, chat),
                ),
                onTap: () => openChat(context, chat.id, chat.characterId),
                onLongPress: () => _options(context, chat),
              ),
          ],
        ),
      ),
    );
  }

  static String _titleOf(ChatInfo chat) =>
      chat.title.isEmpty ? chat.name : chat.title;

  static String _previewOf(AppModel app, ChatInfo chat) => fillNames(
    chat.preview,
    chat.name,
    app.persona.nameOr,
  ).replaceAll('*', '').replaceAll(RegExp(r'\s+'), ' ');

  void _options(BuildContext context, ChatInfo chat) {
    final app = AppScope.of(context);
    showChoices(context, [
      (
        icon: chat.pinned ? Icons.push_pin_outlined : Icons.push_pin,
        name: chat.pinned ? 'Unpin' : 'Pin to the top',
        action: () => app.pinChat(chat.id, pinned: !chat.pinned),
      ),
      (
        icon: Icons.edit_outlined,
        name: 'Rename',
        action: () async {
          final title = await askForText(
            context,
            title: 'Name this chat',
            value: chat.title,
            hint: chat.name,
          );
          if (title != null) app.renameChat(chat.id, title);
        },
      ),
      (
        icon: Icons.copy_all_outlined,
        name: 'Make a copy',
        action: () => app.copyChat(chat.id),
      ),
      (
        icon: Icons.delete_outline,
        name: 'Delete',
        action: () async {
          if (await confirmDelete(
            context,
            'Delete this chat?',
            "“${_titleOf(chat)}” can't be brought back, and later chats "
                'forget what happened in it.',
          )) {
            app.deleteChat(chat.id);
          }
        },
      ),
    ]);
  }

  Widget _welcome(BuildContext context, bool connected) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          children: [
            Text(
              connected ? 'Who will you meet?' : 'Every story needs a voice.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 12),
            Text(
              connected
                  ? 'Your model is ready. Bring in a character card, make '
                        'someone new, or start with ours.'
                  : 'Connect a model first. It can run on your own computer '
                        'or come from an online service.',
              textAlign: TextAlign.center,
              style: TextStyle(
                height: 1.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: connected ? onCharacters : onConnect,
              child: Text(connected ? 'Pick a character' : 'Connect a model'),
            ),
          ],
        ),
      ),
    ),
  );
}
