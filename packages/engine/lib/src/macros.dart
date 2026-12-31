import 'dart:math';

import 'text_kinds.dart';

/// Fills in dice, picks and dates, such as {{roll:2d6+1}}, {{random:a,b}} and
/// {{date}}. Names stay as they are, for [fillNames].
///
/// The same [seed] always gives the same result, so text that is sent with
/// every reply doesn't change each time.
String fillMacros(String text, {int? seed, DateTime? now}) {
  if (!text.contains('{{')) return text;
  final time = now ?? DateTime.now();
  final random = Random(seed);
  String two(int number) => '$number'.padLeft(2, '0');
  return text.replaceAllMapped(_macro, (match) {
    final name = match[1]!.toLowerCase();
    final rest = (match[2] ?? '').replaceFirst(RegExp('^::?'), '');
    return switch (name) {
      'roll' || 'dice' => _roll(rest, random) ?? match[0]!,
      'random' || 'pick' => _pick(rest, random) ?? match[0]!,
      'date' => '${time.day} ${_months[time.month - 1]} ${time.year}',
      'time' => '${two(time.hour)}:${two(time.minute)}',
      'weekday' => _days[time.weekday - 1],
      'isodate' => '${time.year}-${two(time.month)}-${two(time.day)}',
      'newline' => '\n',
      // A note to oneself.
      '//' => '',
      _ => match[0]!,
    };
  });
}

final _macro = RegExp(
  r'\{\{\s*(//|[a-z]+)\s*(:{1,2}[^{}]*|[^{}]*)\}\}',
  caseSensitive: false,
);

/// Whether [text] is [template], with anything in the place of its dice, picks
/// and dates. With [plainly], marks and spaces don't count.
bool madeFrom(String template, String text, {bool plainly = false}) {
  if (plainly) text = wordsOf(text);
  final fixed = <String>[];
  var from = 0;
  void keep(int to) {
    final part = template.substring(from, to);
    fixed.add(plainly ? wordsOf(part) : part);
  }

  for (final match in _macro.allMatches(template)) {
    if (!_filled.contains(match[1]!.toLowerCase())) continue;
    keep(match.start);
    from = match.end;
  }
  keep(template.length);
  if (fixed.length == 1) return fixed.single == text;
  // Nothing but dice would fit any text.
  if (fixed.every((part) => part.trim().isEmpty)) return false;
  return RegExp(
    '^${fixed.map(RegExp.escape).join('.*?')}\$',
    dotAll: true,
  ).hasMatch(text);
}

const _filled = {
  'roll', 'dice', 'random', 'pick', 'date', 'time', 'weekday', //
  'isodate', 'newline', '//',
};

String? _roll(String text, Random random) {
  final dice = RegExp(
    r'^\s*(\d{0,3})\s*d\s*(\d{1,6})\s*(?:([+-])\s*(\d{1,6}))?\s*$',
    caseSensitive: false,
  ).firstMatch(text);
  // {{roll:20}} means one die with 20 sides.
  final sides = int.tryParse(dice?[2] ?? text.trim()) ?? 0;
  if (sides < 1 || sides > 1000000) return null;
  final count = int.tryParse(dice?[1] ?? '') ?? 1;
  var sum = 0;
  for (var i = 0; i < count; i++) {
    sum += random.nextInt(sides) + 1;
  }
  final extra = int.tryParse(dice?[4] ?? '') ?? 0;
  return '${dice?[3] == '-' ? sum - extra : sum + extra}';
}

String? _pick(String text, Random random) {
  final options = text.contains('::') ? text.split('::') : text.split(',');
  if (text.trim().isEmpty) return null;
  return options[random.nextInt(options.length)].trim();
}

/// Stays the same between runs, unlike hashCode.
int seedOf(String text) =>
    text.codeUnits.fold(7, (hash, unit) => (hash * 31 + unit) & 0x3fffffff);

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];
const _days = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];
