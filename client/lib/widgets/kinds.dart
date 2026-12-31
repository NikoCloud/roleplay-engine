import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

/// How each kind of text looks on the chat's dark background.
extension KindLook on PartKind {
  String get label => switch (this) {
    PartKind.speech => 'Speech',
    PartKind.action => 'Action',
    PartKind.thought => 'Thought',
    PartKind.direction => 'Direction',
  };

  IconData get icon => switch (this) {
    PartKind.speech => Icons.chat_bubble_outline,
    PartKind.action => Icons.directions_run,
    PartKind.thought => Icons.cloud_outlined,
    PartKind.direction => Icons.movie_outlined,
  };

  Color get color => switch (this) {
    PartKind.speech => const Color(0xFFFFFFFF),
    PartKind.action => const Color(0xFFFFCC80),
    PartKind.thought => const Color(0xFFD7B8FF),
    PartKind.direction => const Color(0xFF80E0D0),
  };

  TextStyle get style => TextStyle(
    color: color,
    fontStyle: this == PartKind.speech ? null : FontStyle.italic,
  );
}

/// A text box that remembers which kind every letter was typed as.
class KindController extends TextEditingController {
  KindController([List<MessagePart> parts = const []]) {
    load(parts);
  }

  /// Replaces everything with [parts].
  void load(List<MessagePart> parts) {
    final all = <PartKind>[];
    final text = StringBuffer();
    for (final part in parts) {
      final piece = text.isEmpty ? part.text : ' ${part.text}';
      text.write(piece);
      all.addAll(List.filled(piece.length, part.kind));
    }
    // First, because setting the text redraws the box.
    _kinds = all;
    super.value = TextEditingValue(
      text: '$text',
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  List<PartKind> _kinds = [];

  /// The kind that new letters get.
  PartKind current = PartKind.speech;

  @override
  set value(TextEditingValue next) {
    final before = text;
    final after = next.text;
    if (before != after) {
      // What follows the cursor is what was there before.
      final caret = next.selection.isValid
          ? next.selection.extentOffset
          : after.length;
      final shorter = before.length < after.length
          ? before.length
          : after.length;
      var tail = 0;
      while (tail < shorter &&
          tail < after.length - caret &&
          before[before.length - 1 - tail] == after[after.length - 1 - tail]) {
        tail++;
      }
      var head = 0;
      while (head < shorter - tail && before[head] == after[head]) {
        head++;
      }
      _kinds = [
        ..._kinds.take(head),
        ...List.filled(after.length - head - tail, current),
        ..._kinds.skip(before.length - tail),
      ];
    }
    super.value = next;
  }

  /// Changes the selected text, or what comes next when nothing is selected.
  void pick(PartKind kind) {
    if (selection.isValid && !selection.isCollapsed) {
      _kinds = [..._kinds]..fillRange(selection.start, selection.end, kind);
    } else {
      current = kind;
    }
    notifyListeners();
  }

  /// Everything as it is, line breaks included.
  List<(PartKind, String)> get runs => _runs;
  set runs(List<(PartKind, String)> value) {
    _kinds = [
      for (final (kind, text) in value) ...List.filled(text.length, kind),
    ];
    super.value = TextEditingValue(text: value.map((run) => run.$2).join());
  }

  List<(PartKind, String)> get _runs {
    final runs = <(PartKind, String)>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || _kinds[i] != _kinds[start]) {
        runs.add((_kinds[start], text.substring(start, i)));
        start = i;
      }
    }
    return runs;
  }

  List<MessagePart> get parts => [
    for (final (kind, text) in _runs)
      if (text.trim().isNotEmpty) MessagePart(kind, text.trim()),
  ];

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) => TextSpan(
    style: style,
    children: [
      for (final (kind, text) in _runs) TextSpan(text: text, style: kind.style),
    ],
  );
}

/// The row of four buttons. Tapping one is like picking up a different pen.
class KindButtons extends StatelessWidget {
  const KindButtons({required this.controller, super.key});

  final KindController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Row(
      children: [
        for (final kind in PartKind.values)
          Expanded(
            child: _KindButton(
              kind: kind,
              on: controller.current == kind,
              onTap: () => controller.pick(kind),
            ),
          ),
      ],
    ),
  );
}

class _KindButton extends StatelessWidget {
  const _KindButton({
    required this.kind,
    required this.on,
    required this.onTap,
  });

  final PartKind kind;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    child: InkWell(
      // Keeps the keyboard open while switching.
      canRequestFocus: false,
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 52,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: on ? kind.color.withValues(alpha: 0.2) : null,
          border: Border.all(color: on ? kind.color : Colors.transparent),
          borderRadius: BorderRadius.circular(14),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            children: [
              Icon(kind.icon, size: 20, color: kind.color),
              Text(
                kind.label,
                style: TextStyle(fontSize: 12, color: kind.color),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
