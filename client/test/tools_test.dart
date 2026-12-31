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
