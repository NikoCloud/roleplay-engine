import 'dart:async';
import 'dart:typed_data';

import 'package:engine/engine.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../starters.dart';
import '../widgets/common.dart';
import 'character_editor.dart';
import 'character_page.dart';
import 'saves_screen.dart';

class CharactersScreen extends StatefulWidget {
  const CharactersScreen({super.key});

  @override
  State<CharactersScreen> createState() => _CharactersScreenState();
}

class _CharactersScreenState extends State<CharactersScreen> {
  String _search = '';

  Future<void> _import() async {
    final app = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final List<XFile> files;
    try {
      files = await openFiles(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Character cards and saves',
            extensions: ['png', 'json', 'jsonl', 'zip'],
            mimeTypes: [
              'image/png',
              'application/json',
              'application/zip',
              'application/octet-stream',
            ],
          ),
        ],
      );
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text("The file picker didn't open.")),
      );
      return;
    }
    final problems = <String>[];
    final added = <int>[];
    final saves = <({String name, Uint8List bytes})>[];
    for (final file in files) {
      String? problem;
      try {
        if (await file.length() > 40 * 1024 * 1024) {
          problem = 'That file is too big to be a character card.';
        } else {
          final bytes = await file.readAsBytes();
          if (SaveExport.isSave(bytes)) {
            saves.add((name: file.name, bytes: bytes));
          } else {
            added.add(app.addCharacter(CharacterCard.fromBytes(bytes)));
          }
        }
      } on CardException catch (error) {
        problem = error.message;
      } on Exception {
        problem = "That file couldn't be opened.";
      }
      if (problem != null) {
        problems.add(files.length == 1 ? problem : '${file.name}: $problem');
      }
    }
    unawaited(app.readNewCards(added));
    if (saves.isNotEmpty && mounted) {
      try {
        final who = await takeSaves(context, saves);
        if (who != null && mounted) unawaited(openSaves(context, who));
      } on SaveException catch (error) {
        problems.add(error.message);
      }
    }
    if (problems.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(problems.join('\n')),
          duration: const Duration(seconds: 8),
          showCloseIcon: true,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final everyone = app.store.characters();
    final shown = [
      for (final info in everyone)
        if (info.name.toLowerCase().contains(_search)) info,
    ];
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: ScreenTitle(
            'Characters',
            actions: [
              IconButton(
                tooltip: 'Make a character',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => openEditor(context),
              ),
              const SizedBox(width: 4),
              IconButton.filled(
                tooltip: 'Import cards',
                icon: const Icon(Icons.add),
                onPressed: _import,
              ),
            ],
          ),
        ),
        if (everyone.length > 6)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Find someone',
                ),
                onChanged: (value) =>
                    setState(() => _search = value.trim().toLowerCase()),
              ),
            ),
          ),
        if (everyone.isEmpty)
          SliverToBoxAdapter(child: _Empty(onImport: _import))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 230,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.68,
              ),
              itemCount: shown.length,
              itemBuilder: (context, index) {
                final info = shown[index];
                return ArtCard(
                  card: app.card(info.id),
                  onTap: () => openCharacter(context, info.id),
                  child: Text(
                    info.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.titleLarge?.copyWith(color: Colors.white),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Character cards are PNG or JSON files. Bring in as many as '
              'you like at once.',
              textAlign: TextAlign.center,
              style: TextStyle(
                height: 1.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: onImport,
              child: const Text('Import cards'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => openEditor(context),
              child: const Text('Make a character'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                final app = AppScope.of(context);
                unawaited(app.readNewCards([app.addCharacter(starter)]));
              },
              child: Text('Meet ${starter.name}, a starter character'),
            ),
          ],
        ),
      ),
    ),
  );
}
