import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import 'look.dart';
import 'widgets/kinds.dart';

/// The colors and letters of a chat. Whatever is null comes from the
/// character's picture or the app.
class ChatLook {
  const ChatLook({
    required this.name,
    this.id = '',
    this.accent,
    this.mine,
    this.theirs,
    this.speech,
    this.action,
    this.thought,
    this.direction,
    this.font = storyFont,
  });

  factory ChatLook.fromJson(Map<String, Object?> json) {
    Color? color(String name) => switch (json[name]) {
      final String text => colorFrom(text),
      _ => null,
    };
    return ChatLook(
      name: switch (json['name']) {
        final String name when name.trim().isNotEmpty => name.trim(),
        _ => 'My theme',
      },
      id: json['id'] as String? ?? '',
      accent: color('accent'),
      mine: color('mine'),
      theirs: color('theirs'),
      speech: color('speech'),
      action: color('action'),
      thought: color('thought'),
      direction: color('direction'),
      font: fonts.containsKey(json['font'])
          ? json['font']! as String
          : storyFont,
    );
  }

  static const format = 'reciprocal-theme';

  /// From before the app had its name.
  static const _oldFormat = 'roleplay-engine-theme';

  static bool isTheme(Map<String, Object?> json) =>
      const [format, _oldFormat].contains(json['format']);

  /// The ones the app comes with, and what people see them called.
  static const fonts = {
    storyFont: 'Book',
    'Inter': 'Plain',
    titleFont: 'Classic',
  };

  static const builtIn = [
    ChatLook(id: 'picture', name: 'From the picture'),
    ChatLook(
      id: 'paper',
      name: 'Paper',
      accent: Color(0xFF9A6B3F),
      mine: Color(0xFFE6D8BD),
      theirs: Color(0xFFF8F3E7),
      speech: Color(0xFF2B2620),
      action: Color(0xFF8A4B1F),
      thought: Color(0xFF6A4596),
      direction: Color(0xFF1F6B62),
    ),
    ChatLook(
      id: 'midnight',
      name: 'Midnight',
      accent: Color(0xFF6C8CFF),
      mine: Color(0xFF24346B),
      theirs: Color(0xFF0D1430),
      action: Color(0xFF9DB7FF),
      font: 'Inter',
    ),
    ChatLook(
      id: 'rose',
      name: 'Rose',
      accent: Color(0xFFE07A9A),
      mine: Color(0xFF6B2540),
      theirs: Color(0xFF2A1019),
      action: Color(0xFFFFB3C7),
      font: titleFont,
    ),
    ChatLook(
      id: 'terminal',
      name: 'Terminal',
      accent: Color(0xFF4BD07A),
      mine: Color(0xFF10331C),
      theirs: Color(0xFF050B07),
      speech: Color(0xFFC9F5D5),
      action: Color(0xFF63E08D),
      font: 'Inter',
    ),
  ];

  final String id;
  final String name;

  /// The color of buttons and marks.
  final Color? accent;

  /// The bubbles.
  final Color? mine;
  final Color? theirs;

  /// The words.
  final Color? speech;
  final Color? action;
  final Color? thought;
  final Color? direction;
  final String font;

  Map<String, Color?> get colors => {
    'accent': accent,
    'mine': mine,
    'theirs': theirs,
    'speech': speech,
    'action': action,
    'thought': thought,
    'direction': direction,
  };

  Map<String, Object?> toJson() => {
    'format': format,
    'id': id,
    'name': name,
    'font': font,
    for (final MapEntry(:key, :value) in colors.entries)
      if (value != null) key: hexOf(value),
  };

  /// A copy with the part called [name] changed.
  ChatLook having(String name, Object? value) => ChatLook.fromJson({
    ...toJson(),
    name: value is Color ? hexOf(value) : value,
  });

  /// Everything a chat needs, on top of the colors a character brings.
  ThemeData themeFor(ColorScheme character) {
    final scheme = accent == null
        ? character
        : ColorScheme.fromSeed(seedColor: accent!, brightness: Brightness.dark);
    final base = chatTheme(scheme);
    return base.copyWith(
      extensions: [
        ChatColors._(
          mine: _bubble(
            mine,
            Color.lerp(
              const Color(0xFF10141B),
              scheme.primaryContainer,
              0.45,
            )!.withValues(alpha: 0.9),
          ),
          theirs: _bubble(theirs, const Color(0xCC0B0E13)),
          words: {
            PartKind.speech: speech ?? PartKind.speech.color,
            PartKind.action: action ?? PartKind.action.color,
            PartKind.thought: thought ?? PartKind.thought.color,
            PartKind.direction: direction ?? PartKind.direction.color,
          },
          font: font,
        ),
      ],
    );
  }

  static Color _bubble(Color? own, Color otherwise) {
    if (own == null) return otherwise;
    // A color in the middle is hard to read on, so nothing shines through.
    final best = [
      Colors.white,
      Colors.black,
    ].map((words) => contrast(words, own)).reduce((a, b) => a > b ? a : b);
    return own.withValues(alpha: best < 7 ? 1 : 0.92);
  }
}

/// The finished colors of a chat's bubbles. Words can always be read,
/// whatever a theme says.
class ChatColors extends ThemeExtension<ChatColors> {
  ChatColors._({
    required this.mine,
    required this.theirs,
    required Map<PartKind, Color> words,
    required this.font,
  }) : _onMine = words.map(
         (kind, color) => MapEntry(kind, readable(color, mine)),
       ),
       _onTheirs = words.map(
         (kind, color) => MapEntry(kind, readable(color, theirs)),
       );

  static ChatColors of(BuildContext context) =>
      Theme.of(context).extension<ChatColors>()!;

  final Color mine;
  final Color theirs;
  final String font;
  final Map<PartKind, Color> _onMine;
  final Map<PartKind, Color> _onTheirs;

  TextStyle style(PartKind kind, {required bool mine}) => TextStyle(
    color: (mine ? _onMine : _onTheirs)[kind],
    fontStyle: kind == PartKind.speech ? null : FontStyle.italic,
  );

  @override
  ChatColors copyWith() => this;

  @override
  ChatColors lerp(ChatColors? other, double t) =>
      t < 0.5 ? this : other ?? this;
}

/// How far apart two colors are, from 1 to 21. Text needs 4.5.
double contrast(Color a, Color b) {
  final first = a.computeLuminance(), second = b.computeLuminance();
  final light = first > second ? first : second;
  final dark = first > second ? second : first;
  return (light + 0.05) / (dark + 0.05);
}

/// [words] as they are when they can be read on [bubble], or as close as
/// possible.
Color readable(Color words, Color bubble) {
  final solid = bubble.withValues(alpha: 1);
  final toward = contrast(Colors.white, solid) > contrast(Colors.black, solid)
      ? Colors.white
      : Colors.black;
  for (var step = 0; step < 10; step++) {
    final now = Color.lerp(words.withValues(alpha: 1), toward, step / 10)!;
    // A little more than needed, for the art behind the bubble.
    if (contrast(now, solid) >= 5.5) return now;
  }
  return toward;
}

String hexOf(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Reads "#RRGGBB". Null when it's something else.
Color? colorFrom(String text) {
  final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text.trim());
  return match == null
      ? null
      : Color(0xFF000000 | int.parse(match[1]!, radix: 16));
}
