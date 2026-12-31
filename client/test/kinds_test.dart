import 'package:engine/engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roleplay_app/widgets/kinds.dart';

void main() {
  void type(KindController box, String text, int caret) =>
      box.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: caret),
      );

  test('all four kinds in one message, corrected in the middle', () {
    final box = KindController();
    type(box, 'Hi. ', 4);
    box.pick(PartKind.action);
    type(box, 'Hi. waves ', 10);
    box.pick(PartKind.thought);
    type(box, 'Hi. waves odd ', 14);
    box.pick(PartKind.direction);
    type(box, 'Hi. waves odd rain', 18);
    // A second "a" goes in next to the first one, as speech.
    box.pick(PartKind.speech);
    type(box, 'Hi. waaves odd rain', 7);
    expect(box.parts, const [
      MessagePart(PartKind.speech, 'Hi.'),
      MessagePart(PartKind.action, 'wa'),
      MessagePart(PartKind.speech, 'a'),
      MessagePart(PartKind.action, 'ves'),
      MessagePart(PartKind.thought, 'odd'),
      MessagePart(PartKind.direction, 'rain'),
    ]);
  });

  test('selected text changes kind, and typing carries on as before', () {
    final box = KindController();
    type(box, 'Hello there', 11);
    box
      ..selection = const TextSelection(baseOffset: 6, extentOffset: 11)
      ..pick(PartKind.thought);
    expect(box.current, PartKind.speech);
    expect(box.parts, const [
      MessagePart(PartKind.speech, 'Hello'),
      MessagePart(PartKind.thought, 'there'),
    ]);
  });

  test('deleting, replacing and clearing keep the kinds in step', () {
    final box = KindController(const [
      MessagePart(PartKind.speech, 'one'),
      MessagePart(PartKind.action, 'two'),
    ]);
    expect(box.text, 'one two');
    type(box, 'one to', 5);
    expect(box.parts.last, const MessagePart(PartKind.action, 'to'));
    type(box, '', 0);
    expect(box.parts, isEmpty);
    type(box, '👋', 2);
    expect(box.parts.single.text, '👋');
  });
}
