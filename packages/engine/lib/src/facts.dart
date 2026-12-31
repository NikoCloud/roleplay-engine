import 'age_lock.dart';

/// How things stand in a story right now, by the names in [factNames].
typedef Facts = Map<String, String>;

/// What each fact means, asked and shown in the same words.
const factNames = {
  'character_place': 'Where {{char}} is',
  'character_wearing': 'What {{char}} is wearing',
  'character_holding': 'What {{char}} is holding or carrying',
  'you_place': 'Where {{user}} is',
  'you_wearing': 'What {{user}} is wearing',
  'you_holding': 'What {{user}} is holding or carrying',
  'character_relationship': 'What {{user}} is to {{char}}',
  'character_feeling': 'How {{char}} feels, and why',
  'character_toward_you': 'How {{char}} feels about {{user}} now',
};

const placeAndThings = [
  'character_place', 'character_wearing', 'character_holding', //
  'you_place', 'you_wearing', 'you_holding',
];
const feelings = [
  'character_relationship', 'character_feeling', 'character_toward_you', //
];

/// Keeps only what code understands from a model's answer about [names].
///
/// An empty value means the fact is over, such as something put down.
Facts factsFrom(
  Map<String, Object?> answer,
  Iterable<String> names, {
  required bool locked,
}) {
  final facts = <String, String>{};
  for (final name in names) {
    final said = answer[name];
    if (said is! String) continue;
    var value = said.replaceAll(RegExp(r'\s+'), ' ').trim();
    final plain = value.toLowerCase().replaceAll(RegExp(r'[.\s]+$'), '');
    if (_noNews.contains(plain) || _unsaid.hasMatch(plain)) continue;
    // Models like to explain what isn't there: "Nothing, she put it down".
    if (_nothing.hasMatch(plain)) value = '';
    if (value.length > 200) value = '${value.substring(0, 199)}…';
    if (locked && breaksAgeLock(value)) continue;
    facts[name] = value;
  }
  return facts;
}

const _noNews = {
  'unchanged', 'no change', 'same', 'unknown', 'unclear', 'n/a', 'null', //
};

// "Unstated, presumably at home" is a guess, not something the text says.
final _unsaid = RegExp(
  r'^(?:unstated|unspecified|unmentioned|not '
  r'(?:stated|mentioned|specified|described|given))\b',
);
final _nothing = RegExp(
  r'^(?:none|nothing)(?:$|\s(?:stated|mentioned|specified)\b|[\s,;:(]*(?:stated|mentioned|specified|yet|now|any ?more)?$|\s*[—–,;:(-])',
);

/// Puts [changes] on top of [facts].
Facts withChanges(Facts facts, Facts changes) =>
    {...facts, ...changes}..removeWhere((_, value) => value.isEmpty);
