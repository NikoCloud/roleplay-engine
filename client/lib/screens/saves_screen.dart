import 'dart:convert';
import 'dart:typed_data';

import 'package:engine/engine.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../files.dart';
import '../look.dart';
import '../widgets/common.dart';
import 'chat_screen.dart';

Future<void> openSaves(BuildContext context, int characterId) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => SavesScreen(characterId: characterId),
  ),
);

/// Puts opened save files with their characters. Returns who the last one is
/// with, or null when nothing was added.
Future<int?> takeSaves(
  BuildContext context,
  List<({String name, Uint8List bytes})> files, {
  int? characterId,
}) async {
  final app = AppScope.of(context);
  int? where;
  for (final save in SaveExport.open(files)) {
    var id = app.characterFor(save, near: characterId);
    if (id == null && save.card == null) {
      if (!context.mounted) return where;
      id = await _askWho(context, app, save);
      if (id == null) continue;
    }
    where = app.takeSave(save, id);
  }
  return where;
}

/// Only for a conversation from elsewhere that doesn't say enough.
Future<int?> _askWho(BuildContext context, AppModel app, SaveFile save) async {
  final everyone = app.store.characters();
  if (everyone.isEmpty) {
    throw SaveException(
      'Import the card of ${save.characterName ?? 'this character'} first, '
      'and then open this chat.',
    );
  }
  return showDialog<int>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(
        save.characterName == null
            ? 'Who is this chat with?'
            : 'Which character is ${save.characterName}?',
      ),
      children: [
        for (final info in everyone)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, info.id),
            child: Text(info.name),
          ),
      ],
    ),
  );
}

/// The points in a story to carry on from, or to bring to another scenario.
class SavesScreen extends StatelessWidget {
  const SavesScreen({required this.characterId, super.key});

  final int characterId;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (!app.store.characters().any((info) => info.id == characterId)) {
      return const Scaffold();
    }
    final card = app.card(characterId);
    final saves = app.store.saves(characterId);
    return Theme(
      data: chatTheme(app.colorsOf(characterId)),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text('Saves with ${card.name}')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                  children: [
                    if (saves.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                        child: Text(
                          'No saves yet. In a chat, the bookmark at the top '
                          'saves the story as it is right then.',
                          style: TextStyle(
                            height: 1.5,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    for (final save in saves) _save(context, app, card, save),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      leading: const Icon(Icons.folder_open_outlined),
                      title: const Text('Open a file'),
                      subtitle: const Text('A save, or a SillyTavern chat'),
                      onTap: () => _open(context),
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

  Widget _save(
    BuildContext context,
    AppModel app,
    CharacterCard card,
    SaveInfo save,
  ) {
    final words = MaterialLocalizations.of(context);
    final made = save.made.toLocal();
    final quiet = Theme.of(context).colorScheme.onSurfaceVariant;
    final last = fillNames(
      save.preview,
      card.name,
      app.persona.nameOr,
    ).replaceAll('*', '').replaceAll(RegExp(r'\s+'), ' ');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => save.messages == 0
            ? _elsewhere(context, app, card, save)
            : _go(context, app.carryOnFrom(characterId, save.id)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      save.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Options for ${save.name}',
                    icon: const Icon(Icons.more_vert),
                    onPressed: () => _options(context, app, save),
                  ),
                ],
              ),
              Text(
                [
                  words.formatMediumDate(made),
                  words.formatTimeOfDay(TimeOfDay.fromDateTime(made)),
                  if (card.greetings.length > 1 && save.messages > 0)
                    'opening ${save.opening + 1}',
                  if (save.messages == 0) 'memories only',
                ].join(', '),
                style: TextStyle(color: quiet, fontSize: 13),
              ),
              if (last.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 12),
                  child: Text(
                    last,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _elsewhere(context, app, card, save),
                  child: const Text('Use in another scenario'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Back from the chat leads to the character, not to this list.
  void _go(BuildContext context, int chatId) => Navigator.pushReplacement(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ChatScreen(chatId: chatId, characterId: characterId),
    ),
  );

  void _elsewhere(
    BuildContext context,
    AppModel app,
    CharacterCard card,
    SaveInfo save,
  ) {
    void start(int opening) => _go(
      context,
      app.startChat(characterId, opening: opening, from: save.id),
    );
    if (card.greetings.length < 2) return start(0);
    showChoices(context, [
      for (final (index, opening) in card.greetings.indexed)
        (
          icon: Icons.play_arrow_outlined,
          name: shortLine(fillNames(opening, card.name, app.persona.nameOr)),
          action: () => start(index),
        ),
    ]);
  }

  void _options(BuildContext context, AppModel app, SaveInfo save) =>
      showChoices(context, [
        (
          icon: Icons.edit_outlined,
          name: 'Rename',
          action: () async {
            final name = await askForText(
              context,
              title: 'Name this save',
              value: save.name,
            );
            if (name != null && name.isNotEmpty) app.renameSave(save.id, name);
          },
        ),
        (
          icon: Icons.ios_share,
          name: 'Export',
          action: () => _export(context, app, save, whole: true),
        ),
        if (save.messages > 0)
          (
            icon: Icons.chat_outlined,
            name: 'Export only the conversation, for other apps',
            action: () => _export(context, app, save, whole: false),
          ),
        (
          icon: Icons.delete_outline,
          name: 'Delete',
          action: () async {
            if (await confirmDelete(
              context,
              'Delete this save?',
              "“${save.name}” can't be brought back. Chats you started from it "
                  'stay as they are.',
            )) {
              app.deleteSave(save.id);
            }
          },
        ),
      ]);

  Future<void> _export(
    BuildContext context,
    AppModel app,
    SaveInfo save, {
    required bool whole,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    if (whole &&
        !await confirmDelete(
          context,
          'Export this save?',
          'It holds the whole conversation, what they remember, and your '
              'private thoughts. Anyone you give it to can read them.',
          action: 'Export',
          back: 'Cancel',
        )) {
      return;
    }
    final out = SaveExport(
      app.store.saveFile(save.id),
      user: app.persona.nameOr,
    );
    String text;
    try {
      final written = whole
          ? await saveFileAs(
              '${out.fileName}.zip',
              out.zip,
              type: 'application/zip',
            )
          : await saveFileAs(
              '${out.fileName}.jsonl',
              utf8.encode(out.conversation),
              // Android would add an ending of its own to anything it knows.
              type: 'application/octet-stream',
            );
      if (!written) return;
      text = 'Exported.';
    } on Exception {
      text = "The file couldn't be written there.";
    }
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    String? problem;
    try {
      final files = await openFiles(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Saves and chats',
            extensions: ['zip', 'json', 'jsonl'],
            // Android doesn't know .jsonl, so it can come as anything.
            mimeTypes: ['*/*'],
          ),
        ],
      );
      if (files.isEmpty || !context.mounted) return;
      final read = [
        for (final file in files)
          if (await file.length() > 40 * 1024 * 1024)
            throw const SaveException('That file is too big to be a save.')
          else
            (name: file.name, bytes: await file.readAsBytes()),
      ];
      if (!context.mounted) return;
      final where = await takeSaves(context, read, characterId: characterId);
      if (where != null && where != characterId) {
        // It's with someone else, so go to them.
        await navigator.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => SavesScreen(characterId: where),
          ),
        );
      }
    } on SaveException catch (error) {
      problem = error.message;
    } on Exception {
      problem = "That file couldn't be opened.";
    }
    if (problem != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(problem),
          duration: const Duration(seconds: 8),
          showCloseIcon: true,
        ),
      );
    }
  }
}
