import 'dart:convert';

import 'package:engine/engine.dart';
import 'package:test/test.dart';

void main() {
  test('every kind survives saving, whatever the punctuation', () {
    for (final kind in PartKind.values) {
      final part = MessagePart(kind, '*"Hi," she (never) said.*');
      final saved = jsonEncode(part.toJson());
      final loaded = MessagePart.fromJson(
        jsonDecode(saved) as Map<String, Object?>,
      );
      expect(loaded, part);
    }
  });

  test('an unknown kind is an error, not a guess', () {
    expect(
      () => MessagePart.fromJson({'kind': 'whisper', 'text': 'psst'}),
      throwsArgumentError,
    );
  });
}
