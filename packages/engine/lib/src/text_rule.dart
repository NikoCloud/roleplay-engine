import 'dart:async';
import 'dart:isolate';

import 'age_lock.dart';

/// Finds and replaces text on its way to the screen or to the model. What's
/// saved never changes, so turning a rule off brings everything back.
class TextRule {
  TextRule({
    required this.name,
    required this.find,
    this.replace = '',
    this.isPattern = false,
    this.anyCase = true,
    this.shown = true,
    this.sent = false,
    this.replies = true,
    this.mine = false,
    this.on = true,
  });

  factory TextRule.fromJson(Map<String, Object?> json) => TextRule(
    name: json['name'] as String? ?? '',
    find: json['find'] as String? ?? '',
    replace: json['replace'] as String? ?? '',
    isPattern: json['isPattern'] == true,
    anyCase: json['anyCase'] != false,
    shown: json['shown'] != false,
    sent: json['sent'] == true,
    replies: json['replies'] != false,
    mine: json['mine'] == true,
    on: json['on'] != false,
  );

  /// Reads one SillyTavern script. Null when it's something else.
  static TextRule? fromScript(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final find = json['findRegex'];
    if (find is! String || find.isEmpty) return null;
    final written = RegExp(r'^/(.*)/([a-z]*)$', dotAll: true).firstMatch(find);
    final places = json['placement'];
    final onlyShown = json['markdownOnly'] == true;
    final onlySent = json['promptOnly'] == true;
    return TextRule(
      name: json['scriptName'] as String? ?? 'Imported rule',
      find: written?[1] ?? find,
      replace: json['replaceString'] as String? ?? '',
      isPattern: true,
      anyCase: written?[2]?.contains('i') ?? false,
      shown: onlyShown || !onlySent,
      sent: onlySent || !onlyShown,
      mine: places is List && places.contains(1),
      replies: places is! List || places.contains(2),
      on: json['disabled'] != true,
    );
  }

  final String name;
  final String find;
  final String replace;

  /// Whether [find] is a regular expression.
  final bool isPattern;
  final bool anyCase;

  /// Where it applies: on the screen, and in what the model is sent.
  final bool shown;
  final bool sent;

  /// Whose messages it changes.
  final bool replies;
  final bool mine;
  final bool on;

  Map<String, Object?> toJson() => {
    'name': name,
    'find': find,
    'replace': replace,
    'isPattern': isPattern,
    'anyCase': anyCase,
    'shown': shown,
    'sent': sent,
    'replies': replies,
    'mine': mine,
    'on': on,
  };

  TextRule turned({required bool on}) =>
      TextRule.fromJson({...toJson(), 'on': on});

  /// Null when it can't be used.
  late final RegExp? _pattern = () {
    if (find.isEmpty) return null;
    // Most patterns are written for the looser kind, but only the other one
    // knows letters outside English.
    for (final unicode in [true, false]) {
      try {
        return RegExp(
          isPattern ? find : RegExp.escape(find),
          caseSensitive: !anyCase,
          multiLine: true,
          unicode: unicode,
        );
      } on FormatException {
        continue;
      }
    }
    return null;
  }();

  bool get works => _pattern != null;

  String apply(String text) {
    final pattern = _pattern;
    if (pattern == null) return text;
    if (!isPattern) return text.replaceAll(pattern, replace);
    return text.replaceAllMapped(
      pattern,
      (match) => replace.replaceAllMapped(
        RegExp(r'\$(\d)|\$&|\{\{match\}\}', caseSensitive: false),
        (part) {
          final number = int.tryParse(part[1] ?? '0')!;
          return number > match.groupCount ? '' : match[number] ?? '';
        },
      ),
    );
  }

  /// Why this rule can't be used, or null when it's fine.
  ///
  /// Some patterns take forever on the wrong text and would freeze the app.
  /// Such text is tried here first, somewhere it can be stopped.
  Future<String?> check() async {
    if (find.isEmpty) return 'Say what to find.';
    if (!works) return "That pattern isn't written correctly.";
    if (!isPattern) return null;
    final letters = {...'a1 *"\n'.split(''), ...find.split('')};
    final done = ReceivePort();
    final trial = await Isolate.spawn(_try, (
      TextRule.fromJson(toJson()),
      [
        for (final letter in letters.take(40)) ...[
          '${letter * 3000}\u0001',
          '${'$letter ' * 800}\u0001',
        ],
        'She looks up. *She nods.* "Well, 12 of them?" ' * 80,
      ],
      done.sendPort,
    ));
    try {
      await done.first.timeout(const Duration(seconds: 2));
      return null;
    } on TimeoutException {
      return 'That pattern can take forever and would freeze the app.';
    } finally {
      trial.kill(priority: Isolate.immediate);
      done.close();
    }
  }

  static void _try((TextRule, List<String>, SendPort) it) {
    it.$2.forEach(it.$1.apply);
    it.$3.send(null);
  }
}

/// Applies the [rules] that belong here, in order.
///
/// With [locked], a rule can't bring in what the age lock keeps out.
String withRules(
  String text,
  List<TextRule> rules, {
  required bool toModel,
  required bool mine,
  bool locked = false,
}) {
  var now = text;
  for (final rule in rules) {
    if (!rule.on || !(toModel ? rule.sent : rule.shown)) continue;
    if (!(mine ? rule.mine : rule.replies)) continue;
    now = rule.apply(now);
  }
  return locked && now != text && breaksAgeLock(now) ? text : now;
}
