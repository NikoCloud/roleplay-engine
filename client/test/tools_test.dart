import 'dart:convert';

import 'package:engine/engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roleplay_app/app_model.dart';
import 'package:roleplay_app/starters.dart';

import 'helpers.dart';

const phone = Size(360, 740);

Future<void> choose(WidgetTester tester, Finder what) async {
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
