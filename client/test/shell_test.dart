import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roleplay_app/app.dart';

Future<void> _openAt(WidgetTester tester, Size size) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const RoleplayApp());
}

void main() {
  for (final (name, size, bar, rail) in [
    ('phone', const Size(360, 740), findsOneWidget, findsNothing),
    ('computer', const Size(1280, 800), findsNothing, findsOneWidget),
    ('short window', const Size(700, 320), findsNothing, findsOneWidget),
  ]) {
    testWidgets('$name: right layout, and every place opens', (tester) async {
      await _openAt(tester, size);
      expect(find.byType(NavigationBar), bar);
      expect(find.byType(NavigationRail), rail);

      await tester.tap(find.text('Characters'));
      await tester.pumpAndSettle();
      expect(find.text('No characters yet'), findsOneWidget);

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing to set up yet'), findsOneWidget);
    });
  }

  testWidgets('phone: large system text still fits', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openAt(tester, const Size(360, 740));
    expect(tester.takeException(), isNull);
  });

  testWidgets('resizing keeps the open place', (tester) async {
    await _openAt(tester, const Size(1280, 800));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(360, 740);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Nothing to set up yet'), findsOneWidget);
  });
}
