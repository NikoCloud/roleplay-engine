import 'package:engine/engine.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../starters.dart';
import '../widgets/common.dart';
import 'chat_screen.dart';

class CharactersScreen extends StatelessWidget {
  const CharactersScreen({super.key});

  Future<void> _import(BuildContext context) async {
    final app = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    String? problem;
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Character cards',
            extensions: ['png', 'json'],
            mimeTypes: ['image/png', 'application/json'],
          ),
        ],
      );
      if (file == null) return;
      if (await file.length() > 40 * 1024 * 1024) {
        problem = 'That file is too big to be a character card.';
      } else {
        app.addCharacter(CharacterCard.fromBytes(await file.readAsBytes()));
      }
    } on CardException catch (error) {
      problem = error.message;
    } on Exception {
      problem = "That file couldn't be opened.";
    }
    if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final characters = app.store.characters();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _import(context),
                icon: const Icon(Icons.add),
                label: const Text('Import a card'),
              ),
              if (!characters.any((info) => info.name == starter.name))
                OutlinedButton(
                  onPressed: () => app.addCharacter(starter),
                  child: const Text('Add a starter character'),
                ),
            ],
          ),
        ),
        Expanded(
          child: characters.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No characters yet. Cards are PNG or JSON files.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.7,
                  ),
                  itemCount: characters.length,
                  itemBuilder: (context, index) =>
                      _CharacterTile(info: characters[index]),
                ),
        ),
      ],
    );
  }
}

class _CharacterTile extends StatelessWidget {
  const _CharacterTile({required this.info});

  final CharacterInfo info;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    margin: EdgeInsets.zero,
    child: InkWell(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _CharacterSheet(info: info, outer: context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CharacterArt(card: AppScope.of(context).card(info.id)),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              info.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    ),
  );
}

class _CharacterSheet extends StatelessWidget {
  const _CharacterSheet({required this.info, required this.outer});

  final CharacterInfo info;

  /// The screen underneath, which is still there once the sheet closes.
  final BuildContext outer;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(outer);
    final card = app.card(info.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(card.name, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Flexible(
            child: SingleChildScrollView(
              child: Text(
                card.description.isEmpty
                    ? 'This card has no description.'
                    : fillNames(card.description, card.name, 'you'),
              ),
            ),
          ),
          if (card.ageStatus.locked) ...[
            const SizedBox(height: 12),
            Text(
              card.ageStatus == AgeStatus.minor
                  ? 'Someone on this card is, or may be, under 18: nothing '
                        'romantic or sexual.'
                  : "Not clearly an adult on the card: nothing romantic or "
                        'sexual.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              openChat(outer, app.startChat(info.id), info.id);
            },
            child: const Text('Start a chat'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              if (await confirmDelete(
                outer,
                'Delete ${card.name}?',
                "All chats with them go too. This can't be undone.",
              )) {
                app.deleteCharacter(info.id);
              }
            },
            child: const Text('Delete character'),
          ),
        ],
      ),
    );
  }
}
