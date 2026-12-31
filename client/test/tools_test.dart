import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:engine/engine.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reciprocal/app.dart';
import 'package:reciprocal/app_model.dart';
import 'package:reciprocal/chat_look.dart';
import 'package:reciprocal/starters.dart';
import 'package:reciprocal/widgets/attachments.dart';

import 'helpers.dart';

const phone = Size(360, 740);

/// Always picks the same file, and remembers what was saved.
class OnePicker extends FileSelectorPlatform {
  OnePicker(this.name, this.bytes);

  final String name;
  final Uint8List bytes;

  XFile get _file => MemoryFile(name, bytes);

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => _file;

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => [_file];
}

class MemoryFile extends XFile {
  MemoryFile(this.name, this.bytes) : super(name);

  @override
  final String name;
  final Uint8List bytes;

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> openRead([int? start, int? end]) => Stream.value(bytes);
}

Future<void> choose(WidgetTester tester, Finder what) async {
  // Long pages only build what's near.
  if (what.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      what,
      300,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'the one model of 0.6.0 is still there, and more fit next to it',
    () async {
      final vault = MemoryVault()
        ..value = jsonEncode({
          'address': 'http://old.lan/v1',
          'model': 'old',
          'key': 'secret',
        });
      AppModel open(StoryStore store) => AppModel(store: store, vault: vault);
      final app = open(StoryStore.inMemory());
      await app.load();
      expect(app.connection?.model, 'old');
      expect(app.connection?.key, 'secret');

      await app.connect(
        ModelConnection(address: Uri.parse('http://new.lan/v1'), model: 'new'),
      );
      expect(app.connection?.model, 'new');
      final chat = app.startChat(app.addCharacter(starter));
      final old = app.models.first;
      app.setChatSetting(chat, 'model', old.id);
      expect(app.connectionFor(chat)?.model, 'old');
      // Connecting the same one again with a new key replaces it.
      await app.connect(
        ModelConnection(address: old.address, model: 'old', key: 'fresh'),
      );
      expect(app.models, hasLength(2));
      expect(app.connectionFor(chat)?.key, 'fresh');

      final again = open(app.store);
      await again.load();
      expect(again.models, hasLength(2));
      await again.removeModel(old.id);
      expect(again.connectionFor(chat)?.model, 'new');
      expect(vault.value, isNot(contains('fresh')));
    },
  );

  test('themes open with the old label and the new one', () {
    const look = ChatLook(id: 'a', name: 'Mine');
    expect(ChatLook.isTheme(look.toJson()), isTrue);
    expect(ChatLook.isTheme({'format': 'roleplay-engine-theme'}), isTrue);
    expect(ChatLook.isTheme({'format': 'other'}), isFalse);
  });

  testWidgets('a chat picks its own model', (tester) async {
    final app = TestApp();
    await app.connect();
    await app.model.connect(
      ModelConnection(address: Uri.parse('http://big.lan/v1'), model: 'big'),
    );
    app.model.startChat(app.model.addCharacter(starter));
    await app.open(tester, phone);
    await choose(tester, find.text(starter.name));
    await choose(tester, find.byTooltip('Chat settings'));
    await choose(tester, find.text('Model'));
    await choose(tester, find.textContaining('tiny'));
    expect(find.text('tiny'), findsOneWidget);
    expect(app.model.connection?.model, 'big');
    await tester.tapAt(const Offset(5, 300));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(app.prompts.first, contains('"model":"tiny"'));
  });

  testWidgets('lore written here reaches the model', (tester) async {
    final app = TestApp();
    await app.connect();
    final id = app.model.addCharacter(starter);
    app.model.startChat(id);
    await app.open(tester, phone);
    await choose(tester, find.text('Characters'));
    await choose(tester, find.text(starter.name).last);
    await choose(tester, find.text('Lorebooks'));
    expect(find.text("On ${starter.name}'s card"), findsOneWidget);

    // One on the card, and one in a book of its own.
    Future<void> write(String key, String content) async {
      await choose(tester, find.text('New entry'));
      await tester.enterText(find.byType(TextField).at(1), content);
      await tester.enterText(find.byType(TextField).at(2), key);
      await choose(tester, find.text('Save'));
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await choose(tester, find.text("On ${starter.name}'s card"));
    await write('gull', 'The gulls here bite.');
    await choose(tester, find.text('New lorebook'));
    await tester.enterText(find.byType(TextField), 'The island');
    await choose(tester, find.text('Save'));
    await choose(tester, find.text('The island'));
    await write('gull, crab', 'Crabs are holy.');
    expect(find.text('1 entry, used with ${starter.name}'), findsOneWidget);
    expect(app.model.card(id).tags, starter.tags);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await choose(tester, find.text('Carry on'));
    await tester.enterText(find.byType(TextField), 'A gull!');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(app.prompts.first, contains('gulls here bite'));
    expect(app.prompts.first, contains('Crabs are holy'));
  });

  testWidgets('openings and instructions can be edited', (tester) async {
    final app = TestApp();
    final id = app.model.addCharacter(starter);
    await app.open(tester, phone);
    await choose(tester, find.text('Characters'));
    await choose(tester, find.text(starter.name).last);
    await choose(tester, find.byTooltip('Edit'));
    await choose(tester, find.text('Other openings'));
    await choose(tester, find.text('Add an opening'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Opening 2'),
      'Morning.',
    );
    await choose(tester, find.text('Instructions and details'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Instructions for the model'),
      'Keep it short.',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(app.model.card(id).greetings.last, 'Morning.');
    expect(app.model.card(id).systemPrompt, 'Keep it short.');
    expect(app.model.card(id).tags, starter.tags);
  });

  testWidgets('a picture is made small, sent, and shown in the chat', (
    tester,
  ) async {
    final app = TestApp();
    await app.connect();
    app.model.startChat(app.model.addCharacter(starter));
    final big = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
      final image = await recorder.endRecording().toImage(3000, 1000);
      return (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
    }))!;
    final small = (await tester.runAsync(() => preparePicture(big)))!;
    final size = (await tester.runAsync(() => decodeImageFromList(small)))!;
    expect((size.width, size.height), (1536, 512));
    expect(small.take(3), [0xff, 0xd8, 0xff]);
    await expectLater(
      tester.runAsync(
        () => preparePicture(
          Uint8List(9),
        ).then<Object>((_) => 'opened', onError: (Object error) => error),
      ),
      completion(isA<FileException>()),
    );

    FileSelectorPlatform.instance = OnePicker('trip.png', big);
    await app.open(tester, phone);
    await choose(tester, find.text(starter.name));
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show a picture'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (find.text('trip.png').evaluate().isNotEmpty) break;
    }
    expect(find.text('trip.png'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(app.prompts.first, contains('data:image/jpeg;base64,'));
    expect(find.byType(InputChip), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('A picture you showed')),
      findsOneWidget,
    );
  });

  testWidgets('presets, text rules and quick buttons work in a chat', (
    tester,
  ) async {
    final app = TestApp();
    await app.connect();
    final chat = app.model.startChat(app.model.addCharacter(starter));
    await app.open(tester, phone);
    Future<void> back() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await choose(tester, find.text('Settings'));
    await choose(tester, find.text('Presets'));
    await choose(tester, find.text('New preset'));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Poet');
    await tester.enterText(
      find.widgetWithText(TextField, 'How to write'),
      'Write in rhyme.',
    );
    await choose(tester, find.text('Its own reply settings'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(app.model.preset, isNull);
    await back();

    await choose(tester, find.text('Text rules'));
    await choose(tester, find.text('New rule'));
    await tester.enterText(find.widgetWithText(TextField, 'Find'), 'tea');
    await tester.enterText(
      find.widgetWithText(TextField, 'Replace with'),
      'Coffee',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('tea → Coffee'), findsOneWidget);
    await back();

    await choose(tester, find.text('Quick buttons'));
    await choose(tester, find.text('New button'));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Throw');
    await tester.tap(find.text('Action'));
    await tester.enterText(
      find.byType(TextField).last,
      'throws {{roll:1d1}} die',
    );
    await choose(tester, find.text('Send it right away'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await back();

    await choose(tester, find.text('Chats'));
    await choose(tester, find.text(starter.name));
    await choose(tester, find.byTooltip('Chat settings'));
    await choose(tester, find.text('Preset'));
    await choose(tester, find.text('Poet'));
    expect(app.model.presetFor(chat)?.name, 'Poet');
    await tester.tapAt(const Offset(5, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Throw'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(app.prompts.first, contains('Write in rhyme.'));
    expect(app.prompts.first, contains('*throws 1 die*'));
    expect(find.textContaining('Coffee?'), findsOneWidget);
    expect(app.model.store.messages(chat).last.reply, contains('Tea?'));
    expect(app.prompts.join(), isNot(contains('Coffee')));

    // All of it is still there the next time.
    final again = AppModel(store: app.model.store, vault: app.vault);
    expect(again.presetFor(chat)?.instructions, 'Write in rhyme.');
    expect(again.rules.single.replace, 'Coffee');
    expect(again.quickButtons.single.sends, isTrue);
  });

  test('words can be read on any bubble, and themes survive a file', () {
    const odd = ChatLook(
      name: 'Odd',
      mine: Color(0xFF808080),
      theirs: Color(0xFFFFFFFF),
      speech: Color(0xFFFFFF00),
      action: Color(0xFF7F7F7F),
    );
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.teal,
      brightness: Brightness.dark,
    );
    for (final look in [odd, ...ChatLook.builtIn]) {
      final colors = look.themeFor(scheme).extension<ChatColors>()!;
      for (final kind in PartKind.values) {
        for (final mine in [true, false]) {
          expect(
            contrast(
              colors.style(kind, mine: mine).color!,
              (mine ? colors.mine : colors.theirs).withValues(alpha: 1),
            ),
            greaterThanOrEqualTo(4.5),
            reason: '${look.name} $kind',
          );
        }
      }
    }
    final json = jsonDecode(jsonEncode(odd.toJson())) as Map<String, Object?>;
    expect(ChatLook.fromJson(json).toJson(), odd.toJson());
    // A stranger's file can hold anything.
    final broken = ChatLook.fromJson({'name': '', 'mine': 'red', 'font': 'x'});
    expect(broken.mine, isNull);
    expect(broken.name, 'My theme');
    expect(ChatLook.fonts, contains(broken.font));
  });

  testWidgets('a chat has its own theme, and translates its replies', (
    tester,
  ) async {
    final app = TestApp()
      ..answer = (prompt) =>
          prompt.contains('You translate') ? '*Asiente.* ¿Té?' : null;
    await app.connect();
    app.model.language = 'Spanish';
    final chat = app.model.startChat(app.model.addCharacter(starter));
    await app.open(tester, phone);
    await choose(tester, find.text(starter.name));
    await choose(tester, find.byTooltip('Chat settings'));
    await choose(tester, find.text('Theme'));
    await choose(tester, find.text('Paper'));
    expect(app.model.themeFor(chat).name, 'Paper');
    expect(app.model.theme.id, 'picture');
    await choose(tester, find.text('Translate every reply'));
    await tester.tapAt(const Offset(5, 300));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Asiente', findRichText: true), findsOneWidget);
    expect(app.model.store.messages(chat).last.reply, '*She nods.* Tea?');
    await tester.longPress(find.textContaining('Asiente', findRichText: true));
    await tester.pumpAndSettle();
    await choose(tester, find.text('Show the original'));
    expect(find.textContaining('Tea?', findRichText: true), findsOneWidget);
  });

  test('restoring replaces everything, and can be undone', () async {
    final folder = Directory.systemTemp.createTempSync('restore_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    final vault = MemoryVault();
    var app = AppModel(
      store: StoryStore.open('${folder.path}/stories.db'),
      vault: vault,
    )..readsNewCards = false;
    await app.connect(
      ModelConnection(
        address: Uri.parse('http://a.lan/v1'),
        model: 'one',
        key: 'secret',
      ),
    );
    app
      ..startChat(app.addCharacter(starter))
      ..savePreset(const Preset(name: 'Poet'))
      ..backUp('${folder.path}/backup.db');
    expect(
      latin1.decode(File('${folder.path}/backup.db').readAsBytesSync()),
      isNot(contains('secret')),
    );
    app
      ..deleteCharacter(app.store.characters().single.id)
      ..deletePreset(app.presets.single.id);
    await app.removeModel(app.models.single.id);

    File('${folder.path}/backup.db').copySync(app.incoming);
    app = await app.restore();
    expect(app.store.characters().single.name, starter.name);
    expect(app.store.chats(), hasLength(1));
    expect(app.presets.single.name, 'Poet');
    expect(app.news, contains('1 character and 1 chat'));
    expect(app.connection?.model, 'one');
    expect(app.connection?.key, isEmpty);

    // Something else changes nothing at all.
    File(app.incoming).writeAsStringSync('hello');
    await expectLater(app.restore(), throwsA(isA<BackupException>()));
    expect(app.store.chats(), hasLength(1));

    app.beforeRestore!.copySync(app.incoming);
    app = await app.restore();
    expect(app.store.characters(), isEmpty);
    app.beforeRestore!.copySync(app.incoming);
    app = await app.restore();
    expect(app.store.characters(), hasLength(1));
    app.store.close();
  });

  testWidgets('chats can be found, started over and counted', (tester) async {
    final app = TestApp();
    await app.connect();
    final id = app.model.addCharacter(starter);
    final first = app.model.startChat(id);
    app.model
      ..renameChat(first, 'Storm')
      ..startChat(
        app.model.addCharacter(
          CharacterCard.write(name: 'Bo', description: 'Bo is 40 years old.'),
        ),
      );
    await app.open(tester, phone);
    await choose(tester, find.byTooltip('Find a chat'));
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No chat has that name.'), findsOneWidget);
    await choose(tester, find.widgetWithText(ChoiceChip, starter.name));
    expect(find.text('Storm'), findsOneWidget);
    expect(find.byTooltip('Options for Bo'), findsNothing);
    await choose(tester, find.text('Storm'));
    await tester.enterText(find.byType(TextField).last, 'Hello');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await choose(tester, find.byTooltip('Chat settings'));
    await choose(tester, find.text('Statistics'));
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Longest reply'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 300));
    await tester.pumpAndSettle();
    await choose(tester, find.byTooltip('More'));
    await choose(tester, find.text('Start over in a new chat'));
    expect(find.text('Hello'), findsNothing);
    expect(app.model.store.chats(), hasLength(3));
    expect(app.model.store.messages(first), hasLength(3));
  });

  testWidgets('the storage page cleans up and refuses a wrong file', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('storage_test');
    final store = StoryStore.open('${folder.path}/stories.db');
    addTearDown(() {
      store.close();
      folder.deleteSync(recursive: true);
    });
    final model = AppModel(store: store, vault: MemoryVault());
    store.addFile(NewFile.document('a.txt', 'x' * 100000));
    FileSelectorPlatform.instance = OnePicker('a.db', utf8.encode('no'));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = phone;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ReciprocalApp(model: model));
    await choose(tester, find.text('Settings'));
    await choose(tester, find.text('Statistics'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await choose(tester, find.text('Backup and storage'));
    await choose(tester, find.text('Clean up what nothing uses'));
    expect(find.textContaining('freed'), findsOneWidget);
    await choose(tester, find.text('Restore a backup'));
    await tester.tap(find.text('Replace'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.pumpAndSettle();
    expect(File(model.incoming).existsSync(), isFalse);
    expect(find.text('Restore a backup'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('thinking shows only when asked for', (tester) async {
    final app = TestApp();
    await app.connect();
    app.words = ['<think>She is tired.</think>', 'Sit down.'];
    app.model.startChat(app.model.addCharacter(starter));
    await app.open(tester, phone);
    await choose(tester, find.text(starter.name));
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Sit down.'), findsOneWidget);
    expect(find.text("The model's thinking"), findsNothing);
    app.model.look = app.model.look.copyWith(showThinking: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text("The model's thinking"));
    await tester.pumpAndSettle();
    expect(find.text('She is tired.'), findsOneWidget);
  });
}
