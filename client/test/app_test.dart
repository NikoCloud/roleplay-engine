import 'package:engine/engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roleplay_app/app_model.dart';
import 'package:roleplay_app/starters.dart';

import 'helpers.dart';

const phone = Size(360, 740);
const computer = Size(1280, 800);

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
      await tester.tap(find.text('Start a chat'));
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
    await tester.tap(find.byTooltip('Undo the last change'));
    await tester.tap(find.byTooltip('Undo the last change'));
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

    await tester.longPress(find.textContaining('Hello'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(app.model.store.messages(chat), hasLength(1));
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
    await tester.tap(find.text('Model'));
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
    await tester.tap(find.text('Behind each reply'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 changed'), findsOneWidget);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.text('The brief'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new chat remembers the last one, and a menu changes that', (
    tester,
  ) async {
    final app = TestApp();
    await app.connect();
    final card = CharacterCard.write(
      name: 'Ilse',
      description: 'Age: 41. A pilot.',
      firstMessage: 'Who are you?',
    );
    final id = app.model.addCharacter(card);
    final first = app.model.startChat(id);
    app.model.renameChat(first, 'First flight');
    app.model.store
      ..addMessage(
        first,
        1,
        Message.user(const [MessagePart(PartKind.speech, 'Hi')]),
      )
      ..addMoment(first, 'Sam crashed her plane.');
    final second = app.model.startChat(id);
    app.model.renameChat(second, 'Years later');
    await app.open(tester, phone);
    await tester.tap(find.text('Years later'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Remember me?');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(app.prompts.first, contains('Sam crashed her plane.'));

    await tester.tap(find.byTooltip('Chat settings'));
    await tester.pumpAndSettle();
    expect(find.text('0 from this chat, 1 from earlier ones'), findsOneWidget);
    await tester.tap(find.text('What Ilse remembers'));
    await tester.pumpAndSettle();
    expect(find.text('Sam crashed her plane.'), findsOneWidget);
    await tester.tap(find.text('Carries on from'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nothing, a fresh start'));
    await tester.pumpAndSettle();
    expect(find.text('Sam crashed her plane.'), findsNothing);
    expect(app.model.store.earlierChats(second), isEmpty);

    await tester.tap(find.byTooltip('Add something to This chat'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Sam came back.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Sam came back.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('notes left undone are finished when the next chat starts', (
    tester,
  ) async {
    final app = TestApp();
    await app.connect();
    app.answer = (prompt) => prompt.contains('still remember in a year')
        ? '{"moments": ["Sam said goodbye."]}'
        : '{}';
    final id = app.model.addCharacter(starter);
    final first = app.model.startChat(id);
    app.model.store
      ..addMessage(
        first,
        1,
        Message.user(const [MessagePart(PartKind.speech, 'Bye')]),
      )
      ..addMessage(first, 1, Message.character(['Bye.']));
    final second = app.model.startChat(id);
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      earlierMoments(app.model.store, second).single.text,
      'Sam said goodbye.',
    );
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
