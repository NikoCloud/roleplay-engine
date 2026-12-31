import 'package:flutter/material.dart';

import '../app_model.dart';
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
    if (chats.isEmpty) {
      final connected = app.connection != null;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Text(
                connected
                    ? 'Your model is ready. Who do you want to talk to?'
                    : 'Connect a model, then pick someone to talk to.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: connected ? onCharacters : onConnect,
                child: Text(connected ? 'Pick a character' : 'Connect a model'),
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      children: [
        for (final chat in chats)
          ListTile(
            leading: SizedBox.square(
              dimension: 48,
              child: ClipOval(
                child: CharacterArt(
                  card: app.card(chat.characterId),
                  letterSize: 20,
                ),
              ),
            ),
            title: Text(chat.name),
            subtitle: Text(
              chat.preview.replaceAll('*', '').replaceAll('\n', ' '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: 'Delete chat',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirmDelete(
                  context,
                  'Delete this chat?',
                  "The chat with ${chat.name} can't be brought back.",
                )) {
                  app.deleteChat(chat.id);
                }
              },
            ),
            onTap: () => openChat(context, chat.id, chat.characterId),
          ),
      ],
    );
  }
}
