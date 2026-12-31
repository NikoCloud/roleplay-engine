import 'dart:io';

import 'package:engine/engine.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../app_model.dart';
import '../files.dart';
import '../widgets/common.dart';
import '../widgets/items_page.dart';

Future<void> openStorage(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const StorageScreen()),
);

/// Backups, and how much room everything takes.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  bool _working = false;

  /// Shows that something is going on, and says what went wrong.
  Future<void> _run(Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _working = true);
    // Big files hold everything up, so the sign has to be there first.
    await WidgetsBinding.instance.endOfFrame;
    String? problem;
    try {
      await work();
    } on BackupException catch (error) {
      problem = error.message;
    } on Exception {
      problem = "That didn't work. Is there enough room left?";
    }
    if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem)));
    }
    if (mounted) setState(() => _working = false);
  }

  Future<void> _backUp() => _run(() async {
    final app = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final copy = File('${app.store.path}.copy');
    try {
      app.backUp(copy.path);
      final now = DateTime.now().toIso8601String().substring(0, 10);
      if (await saveCopyAs('Stories $now.db', copy.path)) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Everything is backed up.')),
        );
      }
    } finally {
      if (copy.existsSync()) copy.deleteSync();
    }
  });

  Future<void> _restore() async {
    final XFile? file;
    try {
      file = await openFile();
    } on Exception {
      if (mounted) say(context, "The file picker didn't open.");
      return;
    }
    if (file != null) await _replaceWith(file.openRead());
  }

  Future<void> _replaceWith(Stream<List<int>> backup) async {
    if (!await confirmDelete(
          context,
          'Replace everything?',
          'Your characters, chats and settings are replaced by the ones in '
              'the backup. You can go back to how it is now.',
          action: 'Replace',
        ) ||
        !mounted) {
      return;
    }
    await _run(() async {
      final app = AppScope.of(context);
      final incoming = File(app.incoming);
      try {
        await backup.cast<List<int>>().pipe(incoming.openWrite());
        final next = await app.restore();
        if (mounted) ReciprocalApp.restart(context, next);
      } finally {
        if (incoming.existsSync()) incoming.deleteSync();
      }
    });
  }

  Future<void> _clean(
    void Function(StoryStore store) work, {
    String? title,
    String note = '',
  }) async {
    if (title != null &&
        !await confirmDelete(context, title, note, action: 'Clear')) {
      return;
    }
    await _run(() async {
      final app = AppScope.of(context);
      final before = app.store.sizes.everything;
      app.clean(work);
      final freed = before - app.store.sizes.everything;
      say(
        context,
        freed > 0 ? '${sizeOf(freed)} freed.' : 'There was nothing to clean.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final sizes = app.store.sizes;
    final before = app.beforeRestore;
    final heading = Theme.of(context).textTheme.titleLarge;
    const sides = EdgeInsets.symmetric(horizontal: 20);
    return Scaffold(
      appBar: AppBar(title: const Text('Backup and storage')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: AbsorbPointer(
              absorbing: _working,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (_working) const LinearProgressIndicator(),
                  const Help(
                    'A backup is one file with every character, chat, save '
                    'and setting. The keys of your models are left out, so '
                    'type those in again on a new device.',
                  ),
                  ListTile(
                    contentPadding: sides,
                    leading: const Icon(Icons.save_alt),
                    title: const Text('Back up everything'),
                    onTap: _backUp,
                  ),
                  ListTile(
                    contentPadding: sides,
                    leading: const Icon(Icons.settings_backup_restore),
                    title: const Text('Restore a backup'),
                    onTap: _restore,
                  ),
                  if (before != null)
                    ListTile(
                      contentPadding: sides,
                      leading: const Icon(Icons.undo),
                      title: const Text('Go back to before the last restore'),
                      subtitle: Text(sizeOf(before.lengthSync())),
                      onTap: () => _replaceWith(before.openRead()),
                      trailing: IconButton(
                        tooltip: 'Delete that copy',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (await confirmDelete(
                            context,
                            'Delete that copy?',
                            "You can't go back to before the restore then.",
                          )) {
                            setState(before.deleteSync);
                          }
                        },
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                    child: Text(
                      'Room: ${sizeOf(sizes.everything)}',
                      style: heading,
                    ),
                  ),
                  for (final (name, size) in [
                    ('Character pictures', sizes.art),
                    ('Pictures and documents in chats', sizes.files),
                    ('Saves', sizes.saves),
                  ])
                    ListTile(
                      contentPadding: sides,
                      title: Text(name),
                      trailing: Text(sizeOf(size)),
                    ),
                  ListTile(
                    contentPadding: sides,
                    title: const Text('What models were sent'),
                    subtitle: Text(sizeOf(sizes.logs)),
                    trailing: TextButton(
                      onPressed: () => _clean(
                        (store) => store.clearLogs(),
                        title: 'Clear what models were sent?',
                        note:
                            '“Behind each reply” then only shows what '
                            'changed. Your chats stay as they are.',
                      ),
                      child: const Text('Clear'),
                    ),
                  ),
                  ListTile(
                    contentPadding: sides,
                    title: const Text('Undo history'),
                    subtitle: Text(sizeOf(sizes.undo)),
                    trailing: TextButton(
                      onPressed: () => _clean(
                        (store) => store.clearUndo(),
                        title: 'Clear the undo history?',
                        note:
                            "What you did until now can't be undone any "
                            'more. Your chats stay as they are.',
                      ),
                      child: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: sides,
                    child: OutlinedButton.icon(
                      onPressed: () => _clean((_) {}),
                      icon: const Icon(Icons.cleaning_services_outlined),
                      label: const Text('Clean up what nothing uses'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String sizeOf(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
