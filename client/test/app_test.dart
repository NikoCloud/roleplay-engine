import 'dart:convert';
import 'dart:ui' as ui;
import 'package:engine/engine.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:reciprocal/app_model.dart';
import 'package:reciprocal/starters.dart';

import 'helpers.dart';

const phone = Size(360, 740);
const computer = Size(1280, 800);

class _Picker extends FileSelectorPlatform {
  List<(String, Uint8List)> files = [];

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => [for (final (name, bytes) in files) _File(name, bytes)];
}

class _File extends XFile {
  _File(this.name, this.bytes) : super(name);

  @override
  final String name;
  final Uint8List bytes;

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

void main() {
  for (final (name, size, bar, rail) in [
    ('phone', phone, findsOneWidget, findsNothing),
    ('computer', computer, findsNothing, findsOneWidget),
    ('short window', const Size(700, 320), findsNothing, findsOneWidget),
  ]) {
    testWidgets('$name: from nothing to a reply', (tester) async {
      final app = TestApp();
      await app.open(tester, size);
      expect(find.byType(NavigationBar), bar);
      expect(find.byType(NavigationRail), rail);

      await tester.tap(find.text('Connect a model'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'test.lan');
      await tester.scrollUntilVisible(
        find.text('Connect'),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Connect'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(app.vault.value, contains('tiny'));

      await tester.tap(find.text('Pick a character'));
      await tester.pumpAndSettle();
      final meet = find.textContaining('Meet ${starter.name}');
      await tester.ensureVisible(meet);
      await tester.pumpAndSettle();
      await tester.tap(meet);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(starter.name));
      await tester.tap(find.text(starter.name));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start a new chat'));
      await tester.pumpAndSettle();
      expect(find.textContaining('That your boat'), findsOneWidget);

      await tester.tap(find.text('Thought'));
      await tester.enterText(find.byType(TextField), 'She looks cold.');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(find.textContaining('She looks cold.'), findsOneWidget);
      expect(app.prompts, isEmpty);

      await tester.tap(find.text('Speech'));
      await tester.enterText(find.byType(TextField), 'Sorry about that.');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byTooltip('Stop'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tea?'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      // The reply, and the three notes about it.
      expect(app.prompts, hasLength(4));
      expect(app.prompts.join(), isNot(contains('looks cold')));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reroll keeps both versions, and undo removes one', (
    tester,
  ) async {
    final app = TestApp();
    await app.connect();
    app.model.startChat(app.model.addCharacter(starter));
    await app.open(tester, phone);
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();

    app.words = ['Coffee?'];
    await tester.tap(find.byTooltip('Reroll'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Coffee?'), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Earlier version'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tea?'), findsOneWidget);
    await tester.tap(find.byTooltip('Undo the switch to another version'));
    await tester.pumpAndSettle();
    expect(find.text('Undid the switch to another version'), findsOneWidget);
    await tester.tap(find.byTooltip('Undo the reroll'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsNothing);

    // Leaving and coming back shows the same story.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tea?'), findsOneWidget);
  });

  testWidgets('editing and deleting a message', (tester) async {
    final app = TestApp();
    final chat = app.model.startChat(app.model.addCharacter(starter));
    app.model.store.addMessage(
      chat,
      1,
      Message.user(const [MessagePart(PartKind.speech, 'Helo')]),
    );
    await app.open(tester, phone);
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();

    await tester.longPress(find.textContaining('Helo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Hello');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(app.model.store.messages(chat).last.plainText, 'Hello');

    // The button does the same, also from a keyboard.
    final button = find.byTooltip('Message options').last;
    Focus.of(
      tester.element(find.descendant(of: button, matching: find.byType(Icon))),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(app.model.store.messages(chat), hasLength(1));
    expect(find.byTooltip('Undo the delete'), findsOneWidget);
  });

  testWidgets('1,000 messages open at the end, and new text never moves '
      'what is being read', (tester) async {
    final app = TestApp();
    await app.connect();
    final chat = app.model.startChat(app.model.addCharacter(starter));
    for (var i = 0; i < 1000; i++) {
      app.model.store.addMessage(
        chat,
        i + 1,
        i.isEven
            ? Message.user([MessagePart(PartKind.speech, 'line $i')])
            : Message.character(['line $i']),
      );
    }
    app.model.setChatSetting(chat, 'format', 'kept');
    await app.open(tester, phone);
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();
    expect(find.textContaining('line 999'), findsOneWidget);

    app.words = List.filled(30, 'more words here ');
    await tester.enterText(find.byType(TextField), 'Go on');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await tester.pump();
    final reading = find.textContaining('line 985');
    final before = tester.getTopLeft(reading);
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.getTopLeft(reading), before);
    await tester.pumpAndSettle();
    // Lets the notes after the reply finish.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  });

  testWidgets('large system text fits on every screen', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = TestApp();
    app.model.startChat(app.model.addCharacter(starter));
    await app.open(tester, phone);
    await tester.tap(find.text('Characters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Models'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chats'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Something to keep in mind'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Chat settings'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('chats can be pinned, renamed and copied', (tester) async {
    final app = TestApp();
    final id = app.model.addCharacter(starter);
    app.model
      ..startChat(id)
      ..renameChat(app.model.startChat(id), 'Newer');
    await app.open(tester, phone);

    await tester.tap(find.byTooltip('Options for ${starter.name}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'First night');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Options for First night'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin to the top'));
    await tester.pumpAndSettle();
    expect(app.model.store.chats().first.title, 'First night');

    await tester.tap(find.byTooltip('Options for First night'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make a copy'));
    await tester.pumpAndSettle();
    expect(find.text('First night'), findsNWidgets(2));
  });

  testWidgets('a suggestion joins what was typed, and is not sent', (
    tester,
  ) async {
    final app = TestApp();
    await app.connect();
    final chat = app.model.startChat(app.model.addCharacter(starter));
    await app.open(tester, phone);
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Well.');
    app.words = ['*sits* ', 'Tea, please.'];
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Write my next message'));
    await tester.pumpAndSettle();
    expect(find.text('Well. sits Tea, please.'), findsOneWidget);
    expect(app.model.store.messages(chat), hasLength(1));

    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(app.model.store.messages(chat)[1].parts, const [
      MessagePart(PartKind.speech, 'Well.'),
      MessagePart(PartKind.action, 'sits'),
      MessagePart(PartKind.speech, 'Tea, please.'),
    ]);
  });

  testWidgets('a branch opens with the story up to there', (tester) async {
    final app = TestApp();
    final chat = app.model.startChat(app.model.addCharacter(starter));
    app.model.store
      ..addMessage(
        chat,
        1,
        Message.user(const [MessagePart(PartKind.speech, 'Before')]),
      )
      ..addMessage(chat, 1, Message.character(['After']));
    await app.open(tester, phone);
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Before'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Branch from here'));
    await tester.pumpAndSettle();
    expect(find.text('Before'), findsOneWidget);
    expect(find.text('After'), findsNothing);
    expect(app.model.store.messages(chat), hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('making a character, then a persona', (tester) async {
    final app = TestApp();
    await app.open(tester, phone);
    await tester.tap(find.text('Characters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make a character'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Give them a name first.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'Ilse');
    await tester.enterText(find.byType(TextField).at(1), 'Age: 41. A pilot.');

    // Going back by accident doesn't lose it.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ilse'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A pilot.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Personas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New persona'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Sam');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(app.model.persona.name, 'Sam');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a chat starts from the sorted opening, and the user can fix it',
    (tester) async {
      final app = TestApp();
      await app.connect();
      var online = false;
      app.answer = (prompt) => !online
          ? throw http.ClientException('gone')
          : prompt.contains('1. She runs.')
          ? '{"1": "action"}'
          : '{"1": "direction", "2": "speech"}';
      final id = app.model.addCharacter(
        CharacterCard.fromJson(
          '{"data": {"name": "Ona", "description": "Age: 30.", '
          '"first_mes": "It rains. Come in!", '
          '"alternate_greetings": ["She runs."]}}',
        ),
      );
      final chat = app.model.startChat(id);
      Message first() => app.model.store.messages(chat).single;
      Finder said(String text) => find.textContaining(text, findRichText: true);

      // Without the model there is no chat, and no wrong format to see.
      await app.open(tester, phone);
      await tester.tap(find.text('Ona'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(said('Come in!'), findsNothing);

      online = true;
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Getting the story ready…'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(said('Come in!'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(said('It rains. "Come in!"'), findsOneWidget);
      expect(first().reply, '[Scene: It rains.] "Come in!"');
      expect(app.model.card(id).greetings.first, 'It rains. Come in!');

      // The other opening waits for its own turn.
      expect(app.model.profile(id).openings.keys, [0]);
      await tester.tap(find.byTooltip('Later version'));
      await tester.pump();
      expect(said('She runs.'), findsNothing);
      await tester.pumpAndSettle();
      expect(said('She runs.'), findsOneWidget);
      expect(first().reply, '*She runs.*');
      await tester.tap(find.byTooltip('Earlier version'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Characters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ona'));
      await tester.pumpAndSettle();
      for (final name in ['Character sheet', 'It rains. "Come in!"']) {
        await tester.scrollUntilVisible(
          find.text(name),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }
      final box = tester.widget<TextField>(find.byType(TextField)).controller!;
      expect(box.text, 'It rains. "Come in!"');
      box.selection = const TextSelection(baseOffset: 0, extentOffset: 9);
      await tester.tap(find.text('Action'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(first().reply, '*It rains.* "Come in!"');
      expect(find.text('Sorted by you'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an older chat offers to convert, or stays as it is', (
    tester,
  ) async {
    final app = TestApp();
    await app.connect();
    final id = app.model.addCharacter(starter);
    int older(String name) {
      final chat = app.model.startChat(id);
      app.model.store
        ..addMessage(
          chat,
          1,
          Message.user(const [MessagePart(PartKind.speech, 'Hi')]),
        )
        ..addMessage(chat, 1, Message.character(['She nods. "Tea?"']));
      app.model.renameChat(chat, name);
      return chat;
    }

    final first = older('One');
    final second = older('Two');
    String last(int chat) => app.model.store.messages(chat).last.reply;
    app.answer = (prompt) =>
        prompt.contains('You sort') ? '{"1": "action", "2": "speech"}' : null;
    await app.open(tester, phone);

    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert'));
    await tester.pump();
    expect(find.text('Converting, 0 of 1'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.pumpAndSettle();
    expect(last(first), '*She nods.* "Tea?"');
    expect(find.text('Convert'), findsNothing);
    await tester.tap(find.byTooltip('Undo the change of format'));
    await tester.pumpAndSettle();
    expect(last(first), 'She nods. "Tea?"');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Two'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Two'));
    await tester.pumpAndSettle();
    expect(find.text('Convert'), findsNothing);
    expect(last(second), 'She nods. "Tea?"');

    // It's still in the menu for later.
    await tester.tap(find.byTooltip('Chat settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text("Convert to the app's format"),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text("Convert to the app's format"));
    await tester.pumpAndSettle();
    expect(last(second), '*She nods.* "Tea?"');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a chat without a model asks for one first', (tester) async {
    final app = TestApp();
    app.model.startChat(
      app.model.addCharacter(
        CharacterCard.fromJson(
          '{"data": {"name": "Ona", "first_mes": "Come in!"}}',
        ),
      ),
    );
    await app.open(tester, phone);
    await tester.tap(find.text('Ona'));
    await tester.pumpAndSettle();
    expect(find.text('Connect a model'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reading a card fills the sheet, and the user can change it', (
    tester,
  ) async {
    final app = TestApp();
    await app.connect();
    final id = app.model.addCharacter(starter);
    app.answer = (prompt) => prompt.contains('that say it')
        ? '{"records": [{"text": "She is tall.", "quote": "Tall, weathered"}]}'
        : prompt.contains('right when this story starts')
        ? '{"character_place": "the lighthouse"}'
        : '{"level": "high", "how": "stated", "quote": "Dry humor"}';
    await app.open(tester, phone);
    await tester.tap(find.text('Characters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Character sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Character sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read the card'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(app.model.profile(id).leftFor(starter), 0);
    expect(find.text('Read the card again'), findsOneWidget);

    await tester.tap(find.text('She is tall.').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'She is short.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Yours'), findsOneWidget);
    // It was saved, not only shown.
    final saved = app.model.store.profile(id);
    expect(saved.records['about']!.single.text, 'She is short.');
    expect(saved.replacesCard, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the log shows what was sent and what changed', (tester) async {
    final app = TestApp();
    await app.connect();
    app.model.startChat(app.model.addCharacter(starter));
    app.answer = (prompt) => prompt.contains('Where is everyone')
        ? '{"character_place": "the beach"}'
        : null;
    await app.open(tester, phone);
    await tester.tap(find.text(starter.name));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'To the beach');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.byTooltip('Chat settings'));
    await tester.pumpAndSettle();
    expect(find.text('the beach'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Behind each reply'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Behind each reply'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 changed'), findsOneWidget);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.text('The brief'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('saves', () {
    late TestApp app;
    late int id;

    /// Mara's story so far: Sam said goodbye, and one thing is remembered.
    Future<int> start() async {
      app = TestApp();
      await app.connect();
      id = app.model.addCharacter(
        CharacterCard.fromJson(
          jsonEncode({
            'data': {
              'name': 'Ilse',
              'description': 'Age: 41. A pilot.',
              'first_mes': 'Who are you?',
              'alternate_greetings': ['Years later, she waves.'],
            },
          }),
        ),
      );
      final chat = app.model.startChat(id);
      app.model.renameChat(chat, 'First flight');
      app.model.store
        ..addMessage(
          chat,
          1,
          Message.user(const [
            MessagePart(PartKind.speech, 'Bye'),
            MessagePart(PartKind.thought, 'so scared'),
          ]),
        )
        ..addMessage(chat, 1, Message.character(['Bye.']))
        ..addMoment(chat, 'Sam crashed her plane.');
      return chat;
    }

    Future<void> openIlse(WidgetTester tester) async {
      await app.open(tester, phone);
      await tester.tap(find.text('Characters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ilse'));
      await tester.pumpAndSettle();
    }

    Future<void> wait(WidgetTester tester) async {
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    testWidgets('nothing is remembered until a save is used', (tester) async {
      await start();
      await openIlse(tester);
      await tester.tap(find.text('First flight'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Saved as “First flight”'), findsOneWidget);
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'The crash');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start a new chat'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Remember me?');
      await tester.tap(find.byTooltip('Send'));
      await wait(tester);
      // The opening was sorted before there was a chat.
      expect(app.prompts.first, contains('You sort the text'));
      expect(
        app.prompts.firstWhere((prompt) => !prompt.contains('You sort the')),
        contains('Remember me?'),
      );
      expect(app.prompts.join(), isNot(contains('Sam crashed')));
      await tester.pageBack();
      await tester.pumpAndSettle();
      app.prompts.clear();

      await tester.tap(find.text('Load'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use in another scenario'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Years later, she waves.'));
      await wait(tester);
      app.prompts.clear();
      await tester.enterText(find.byType(TextField), 'Remember me?');
      await tester.tap(find.byTooltip('Send'));
      await wait(tester);
      expect(app.prompts.first, contains('Sam crashed her plane.'));
      expect(app.prompts.first, contains('Years later, she waves.'));

      await tester.tap(find.byTooltip('Chat settings'));
      await tester.pumpAndSettle();
      expect(find.text('0 from this chat, 1 from a save'), findsOneWidget);
      await tester.tap(find.text('What Ilse remembers'));
      await tester.pumpAndSettle();
      expect(find.text('The crash'), findsOneWidget);
      await tester.tap(find.text('Sam crashed her plane.'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'She walked away.');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('She walked away.'), findsOneWidget);
      // Only this chat changed.
      final save = app.model.store.saves(id).single;
      expect(
        app.model.store.saveFile(save.id).remembered.single.text,
        'Sam crashed her plane.',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping a save carries on from it', (tester) async {
      final chat = await start();
      app.model.saveChat(chat);
      app.model.deleteChat(chat);
      await openIlse(tester);
      await tester.tap(find.text('Load'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('First flight'));
      await tester.pumpAndSettle();
      expect(find.text('Bye so scared'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Start a new chat'), findsOneWidget);
      expect(app.model.store.saves(id), hasLength(1));
    });

    testWidgets('an earlier message can be saved', (tester) async {
      await start();
      await openIlse(tester);
      await tester.tap(find.text('First flight'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Who are you?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save here'));
      await tester.pumpAndSettle();
      expect(app.model.store.saves(id).single.messages, 1);
      // The offer to rename it doesn't stay in the way.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsNothing);
    });

    testWidgets('files bring everything, and pictures find their character', (
      tester,
    ) async {
      final chat = await start();
      final out = SaveExport(
        app.model.store.saveFile(app.model.saveChat(chat)),
        user: 'Sam',
      );
      final picker = _Picker();
      final before = FileSelectorPlatform.instance;
      FileSelectorPlatform.instance = picker;
      addTearDown(() => FileSelectorPlatform.instance = before);

      // Another device, where nobody is yet.
      app = TestApp();
      await app.connect();
      await app.open(tester, phone);
      await tester.tap(find.text('Characters'));
      await tester.pumpAndSettle();
      picker.files = [('a.zip', out.zip)];
      await tester.tap(find.byTooltip('Import cards'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cards or saves from files'));
      await tester.pumpAndSettle();
      expect(find.text('Saves with Ilse'), findsOneWidget);
      expect(find.text('First flight'), findsOneWidget);
      final there = app.model.store.characters().single.id;
      expect(app.model.card(there).art, isNull);

      // Again changes nothing, and another app's chat goes in the same place.
      picker.files = [('a.zip', out.zip)];
      await tester.tap(find.text('Open a file'));
      await tester.pumpAndSettle();
      expect(app.model.store.saves(there), hasLength(1));
      picker.files = [('Tavern.jsonl', utf8.encode(out.conversation))];
      await tester.tap(find.text('Open a file'));
      await tester.pumpAndSettle();
      expect(find.text('Tavern'), findsOneWidget);
      expect(app.model.store.characters(), hasLength(1));

      picker.files = [('notes.json', utf8.encode('{"a": 1}'))];
      await tester.tap(find.text('Open a file'));
      await tester.pumpAndSettle();
      expect(find.textContaining("isn't a save"), findsOneWidget);

      final withArt = CharacterCard.fromJson(
        app.model.card(there).raw,
        art: Uint8List.fromList([1]),
      );
      expect(app.model.addCharacter(withArt), there);
      expect(app.model.card(there).art, isNotNull);
      expect(app.model.store.saves(there), hasLength(2));
    });

    test('notes the save was too early for are finished', () async {
      final chat = await start();
      app.answer = (prompt) => prompt.contains('still remember in a year')
          ? '{"moments": ["Sam said goodbye."]}'
          : '{}';
      final save = app.model.saveChat(chat);
      final later = app.model.startChat(id, opening: 1, from: save);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(app.model.store.moments(later).map((moment) => moment.text), [
        'Sam crashed her plane.',
        'Sam said goodbye.',
      ]);
      expect(app.model.store.chats(), hasLength(2));
    });

    test('a file cannot get around the lock for minors', () async {
      await start();
      app = TestApp();
      final kid = CharacterCard.write(name: 'Kim', description: 'Age: 12.');
      final save = SaveFile(
        name: 'x',
        made: DateTime(2026),
        card: kid,
        messages: [
          Message.character(['She kissed him.'], id: 1),
        ],
      );
      expect(
        () => app.model.takeSave(save, null),
        throwsA(isA<SaveException>()),
      );
      expect(app.model.store.characters(), isEmpty);
    });
  });

  test('only cards for your own model are read without asking', () async {
    final app = TestApp();
    app.model.store.setSetting('reads_new_cards', '');
    expect(app.model.readsNewCards, isFalse);
    await app.connect();
    expect(app.model.readsNewCards, isTrue);
    await app.model.connect(
      ModelConnection(address: Uri.parse('https://api.test/v1'), model: 'a'),
    );
    expect(app.model.readsNewCards, isFalse);
    app.model.readsNewCards = true;
    expect(app.model.readsNewCards, isTrue);
  });

  testWidgets('choices are still there after a restart', (tester) async {
    final app = TestApp();
    app.model
      ..look = app.model.look.copyWith(storySize: 22, showArt: false)
      ..replies = const ReplySettings(temperature: 0.8, maxTokens: 300)
      ..savePersonas(const [Persona(name: 'A'), Persona(name: 'B')], 1);
    final again = AppModel(
      store: app.model.store,
      vault: app.vault,
      finder: NoServers(),
      client: app.model.client,
    );
    expect(again.look.storySize, 22);
    expect(again.look.showArt, isFalse);
    expect(again.replies.temperature, 0.8);
    expect(again.replies.maxTokens, 300);
    expect(again.persona.name, 'B');
  });

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    testWidgets('$name: the top can be read on a white picture', (
      tester,
    ) async {
      final art = await tester.runAsync(() async {
        final paint = ui.PictureRecorder();
        Canvas(paint).drawColor(Colors.white, BlendMode.src);
        final image = await paint.endRecording().toImage(90, 160);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        return png!.buffer.asUint8List();
      });
      final app = TestApp();
      // As little darkening as the user can pick.
      app.model.look = app.model.look.copyWith(dim: 0);
      final id = app.model.addCharacter(
        CharacterCard.write(name: 'Snow', firstMessage: 'Hello.', art: art),
      );
      app.model.renameChat(app.model.startChat(id), 'White');
      await app.open(tester, size);
      await tester.tap(find.text('White'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (final shown in find.byType(Image).evaluate()) {
          await precacheImage((shown.widget as Image).image, shown);
        }
      });
      await tester.pumpAndSettle();

      final pixels = (await tester.runAsync(() async {
        final layer =
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        final image = await layer.toImage(Offset.zero & size);
        return image.toByteData();
      }))!;
      double lightAt(Offset place) {
        final at = (place.dy.floor() * size.width.toInt() + place.dx.floor());
        return Color(
          0xFF000000 | pixels.getUint32(at * 4) >> 8,
        ).computeLuminance();
      }

      final bar = find.byType(AppBar);
      final title = find.descendant(of: bar, matching: find.text('Snow'));
      final words = Theme.of(
        tester.element(title),
      ).colorScheme.onSurface.computeLuminance();
      // The picture is really there, and really white.
      expect(lightAt(Offset(40, size.height * 0.2)), greaterThan(0.9));
      for (final part in [title, find.byTooltip('Chat settings')]) {
        final area = tester.getRect(part);
        for (final place in [
          area.topLeft + const Offset(-2, 0),
          area.centerLeft + const Offset(-2, 0),
          area.bottomLeft + const Offset(-2, -1),
        ]) {
          final contrast = (words + 0.05) / (lightAt(place) + 0.05);
          expect(contrast, greaterThan(4.5), reason: '$part at $place');
        }
      }
    });
  }

  testWidgets('resizing keeps the open place', (tester) async {
    await TestApp().open(tester, computer);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = phone;
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Personas'), findsOneWidget);
  });
}
