import 'package:engine/engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
      await tester.tap(find.text('Add a starter character'));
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
      expect(app.prompts.single, isNot(contains('looks cold')));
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
    expect(tester.takeException(), isNull);
  });

  testWidgets('resizing keeps the open place', (tester) async {
    await TestApp().open(tester, computer);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = phone;
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Your name in stories'), findsOneWidget);
  });
}
