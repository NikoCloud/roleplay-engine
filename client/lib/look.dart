import 'package:flutter/material.dart';

/// Story text is set like a book. Everything else is plain and quiet.
const storyFont = 'Noto Serif';
const titleFont = 'Newsreader';

const _ink = Color(0xFF11151C);
const _paper = Color(0xFFF4F4F0);
const _ember = Color(0xFFE8735A);

ColorScheme _appColors(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(
    seedColor: _ember,
    brightness: brightness,
  );
  return dark
      ? colors.copyWith(
          surface: _ink,
          onSurface: const Color(0xFFEDE9E1),
          onSurfaceVariant: const Color(0xFFABB1BD),
          surfaceContainerLowest: const Color(0xFF0C0F15),
          surfaceContainerLow: const Color(0xFF171C25),
          surfaceContainer: const Color(0xFF1B212B),
          surfaceContainerHigh: const Color(0xFF232A36),
          surfaceContainerHighest: const Color(0xFF2C3442),
          outlineVariant: const Color(0xFF323B4A),
        )
      : colors.copyWith(
          surface: _paper,
          onSurface: const Color(0xFF1A1F27),
          onSurfaceVariant: const Color(0xFF555D69),
          surfaceContainerLowest: Colors.white,
          surfaceContainerLow: const Color(0xFFFBFBF8),
          surfaceContainer: const Color(0xFFEBECE7),
          surfaceContainerHigh: const Color(0xFFE3E5DF),
          surfaceContainerHighest: const Color(0xFFD9DCD6),
          outlineVariant: const Color(0xFFCDD1CB),
        );
}

ThemeData appTheme(Brightness brightness) => _themeFor(_appColors(brightness));

/// A chat is always dark, because the art is behind it.
ThemeData chatTheme(ColorScheme character) => _themeFor(
  character.copyWith(surface: _ink, onSurface: const Color(0xFFF3EFE8)),
);

ThemeData _themeFor(ColorScheme colors) {
  final base = ThemeData(colorScheme: colors, fontFamily: 'Inter');
  TextStyle title(TextStyle? style, double size) => style!.copyWith(
    fontFamily: titleFont,
    fontWeight: FontWeight.w400,
    fontSize: size,
    height: 1.15,
  );
  final text = base.textTheme;
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );
  const tall = Size(64, 48);
  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    textTheme: text.copyWith(
      headlineLarge: title(text.headlineLarge, 38),
      headlineMedium: title(text.headlineMedium, 30),
      titleLarge: title(text.titleLarge, 24),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: title(
        text.titleLarge,
        24,
      ).copyWith(color: colors.onSurface),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: tall, shape: rounded),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: tall,
        shape: rounded,
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: tall, shape: rounded),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      height: 68,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: colors.surfaceContainerLow,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surfaceContainer,
    ),
    dialogTheme: DialogThemeData(backgroundColor: colors.surfaceContainer),
    drawerTheme: DrawerThemeData(backgroundColor: colors.surfaceContainer),
  );
}

/// The user's own choices about how things look.
class LookSettings {
  const LookSettings({
    this.mode = ThemeMode.system,
    this.storySize = 17,
    this.dim = 0.35,
    this.showArt = true,
    this.showThinking = false,
  });

  factory LookSettings.fromJson(Map<String, Object?> json) => LookSettings(
    mode: ThemeMode.values.asNameMap()[json['mode']] ?? ThemeMode.system,
    storySize: ((json['storySize'] as num?) ?? 17).toDouble().clamp(13, 28),
    dim: ((json['dim'] as num?) ?? 0.35).toDouble().clamp(0, 0.8),
    showArt: json['showArt'] != false,
    showThinking: json['showThinking'] == true,
  );

  final ThemeMode mode;
  final double storySize;

  /// How much the art is darkened behind a chat.
  final double dim;
  final bool showArt;

  /// Whether the model's thinking can be opened above each reply.
  final bool showThinking;

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'storySize': storySize,
    'dim': dim,
    'showArt': showArt,
    'showThinking': showThinking,
  };

  LookSettings copyWith({
    ThemeMode? mode,
    double? storySize,
    double? dim,
    bool? showArt,
    bool? showThinking,
  }) => LookSettings(
    mode: mode ?? this.mode,
    storySize: storySize ?? this.storySize,
    dim: dim ?? this.dim,
    showArt: showArt ?? this.showArt,
    showThinking: showThinking ?? this.showThinking,
  );
}
