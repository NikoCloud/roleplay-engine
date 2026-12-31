import 'dart:io';
import 'dart:typed_data';

import 'package:engine/engine.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Directory folder;
  late StoryStore store;
  late int ana;
  late int chat;
  final picture = NewFile.picture(
    'cat.jpg',
    Uint8List.fromList([0xff, 0xd8, 0xff, ...List.filled(5000, 7)]),
  );
  String at(String name) => '${folder.path}/$name';

  final adult = CharacterCard.write(
    name: 'Ana',
    description: 'Ana is 30 years old.',
    firstMessage: 'Hi.',
    otherOpenings: ['Oh, you.'],
  );

  setUp(() {
    folder = Directory.systemTemp.createTempSync('backup_test');
    store = StoryStore.open(at('stories.db'));
    ana = store.addCharacter(adult);
    chat = store.startChat(ana, greetings: adult.greetings, opening: 1);
    store.addMessage(
      chat,
      1,
      Message.user(
        const [MessagePart(PartKind.speech, 'Look at this.')],
        files: [store.addFile(picture)],
      ),
    );
    store.addMessage(chat, 2, Message.character(['One two', 'Three']));
  });
  tearDown(() async {
    store.close();
    // Windows may still be scanning the new files.
    for (var left = 20; ; left--) {
      try {
        return folder.deleteSync(recursive: true);
      } on FileSystemException {
        if (left == 0) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  test('a backup brings everything back', () {
    store
      ..addSave(chat)
      ..setSetting('look', '{}')
      ..backUp(at('b.db'), note: 'models');
    // Doing it again replaces the file.
    store.backUp(at('b.db'), note: 'models');
    final report = StoryStore.checkBackup(at('b.db'));
    expect(report.characters, 1);
    expect(report.chats, 1);
    expect(report.leftOut, isEmpty);
    expect(report.note, 'models');
    final back = StoryStore.open(at('b.db'));
    addTearDown(back.close);
    expect(back.character(ana).raw, adult.raw);
    expect(back.saves(ana), hasLength(1));
    final message = back.messages(chat)[1];
    expect(back.file(message.files.single.id), picture.bytes);
    expect(back.canUndo(chat), isTrue);
    expect(back.setting('backup_note'), isNull);
  });

  test('other files, newer ones and altered ones are refused', () {
    void change(String name, String sql) {
      store.backUp(at(name));
      sqlite3.open(at(name))
        ..execute(sql)
        ..close();
    }

    File(at('text.db')).writeAsStringSync('Hello there' * 100);
    File(at('empty.db')).writeAsStringSync('');
    sqlite3.open(at('other.db'))
      ..execute('CREATE TABLE a(b)')
      ..userVersion = 2
      ..close();
    change('newer.db', 'PRAGMA user_version = 99');
    change(
      'trigger.db',
      'CREATE TRIGGER t AFTER DELETE ON chats BEGIN DELETE FROM saves; END',
    );
    change('table.db', 'CREATE TABLE extra(a)');
    store.backUp(at('cut.db'));
    final whole = File(at('cut.db')).readAsBytesSync();
    File(
      at('cut.db'),
    ).writeAsBytesSync(whole.sublist(0, whole.length ~/ 2 ~/ 4096 * 4096));
    for (final name in [
      'text.db',
      'empty.db',
      'other.db',
      'newer.db',
      'trigger.db',
      'table.db',
      'cut.db',
    ]) {
      expect(
        () => StoryStore.checkBackup(at(name)),
        throwsA(isA<BackupException>()),
        reason: name,
      );
    }
  });

  test('what the age lock stops, or nobody can read, stays out', () {
    final kim = CharacterCard.write(name: 'Kim', description: 'A baker.');
    final id = store.addCharacter(kim);
    final fine = store.startChat(id, greetings: const ['Hello.']);
    final bad = store.startChat(id, greetings: const ['They kiss.']);
    store
      ..addSave(fine)
      ..addSave(bad)
      ..addCharacter(CharacterCard.write(name: 'Odd', description: 'x'))
      ..backUp(at('b.db'));
    sqlite3.open(at('b.db'))
      ..execute("UPDATE characters SET card = 'no' WHERE name = 'Odd'")
      ..close();
    final report = StoryStore.checkBackup(at('b.db'));
    expect(report.leftOut, hasLength(3));
    expect(report.characters, 2);
    expect(report.chats, 2);
    // Nothing here changed.
    expect(store.characters(), hasLength(3));
  });

  test('cleaning up only removes what nothing uses', () {
    final lost = store.addFile(NewFile.document('old.txt', 'Old'));
    final saved = store.addFile(NewFile.document('kept.txt', 'Kept'));
    final other = store.startChat(ana);
    store.addMessage(other, 1, Message.user(const [], files: [saved]));
    store
      ..addSave(other)
      ..deleteChat(other)
      ..addJob(
        chat,
        const JobRecord(
          messageId: 1,
          print: 'p',
          name: 'reply',
          status: JobStatus.done,
          took: Duration(seconds: 3),
          sent: 'A long prompt',
          got: 'A reply',
        ),
      );
    final files = store.messages(chat)[1].files;
    store.undo(chat);
    store.undo(chat);
    // The picture's message is gone, and nothing can bring it back.
    store.shrink();
    expect(store.file(files.single.id), isNull);
    expect(store.file(lost.id), isNull);
    expect(store.file(saved.id), isNotNull);

    store.addMessage(
      chat,
      1,
      Message.user(const [], files: [store.addFile(picture)]),
    );
    store.deleteMessage(chat, 2, store.messages(chat).last.id);
    store.shrink();
    // Undo still needs it.
    expect(store.file(files.single.id), isNotNull);
    expect(store.sizes.logs, greaterThan(0));
    expect(store.sizes.undo, greaterThan(0));
    store
      ..clearLogs()
      ..clearUndo()
      ..shrink();
    expect(store.sizes.logs, 0);
    expect(store.sizes.undo, 0);
    expect(store.file(files.single.id), isNull);
    expect(store.jobs(chat).single.status, JobStatus.done);
    expect(store.canUndo(chat), isFalse);
  });

  test('starting over keeps how the story began', () {
    store
      ..setChatNote(chat, 'It rains.')
      ..setChatSetting(chat, 'theme', 'paper');
    final again = store.startOver(chat, greetings: adult.greetings);
    expect(store.messages(again).single.reply, 'Oh, you.');
    expect(store.chatNote(again), 'It rains.');
    expect(store.chatSettings(again), {'theme': 'paper'});
    expect(store.messages(chat), hasLength(3));
  });

  test('the numbers add up', () {
    final stats = store.stats(chat: chat);
    expect(stats.mine, 1);
    expect(stats.replies, 2);
    expect(stats.versions, 4);
    expect(stats.myWords, 3);
    expect(stats.theirWords, 4);
    expect(stats.longest, 2);
    expect(store.stats(character: ana), stats);
    expect(store.stats(), stats);
    expect(store.stats(character: 99).replies, 0);
  });
}
