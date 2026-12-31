import 'card.dart';
import 'facts.dart';
import 'records.dart';
import 'text_kinds.dart';

enum TraitLevel { low, medium, high }

/// One side of a personality.
///
/// This is the only place a trait is described. The importer's question, the
/// user's choices and what the model is told all come from here.
class Trait {
  const Trait(
    this.id,
    this.name,
    this.question, {
    required this.low,
    required this.medium,
    required this.high,
    this.adultsOnly = false,
  });

  final String id;
  final String name;
  final String question;

  /// How it shows, as behavior. The model never sees a label like "loyal".
  final String low;
  final String medium;
  final String high;
  final bool adultsOnly;

  String at(TraitLevel level) => switch (level) {
    TraitLevel.low => low,
    TraitLevel.medium => medium,
    TraitLevel.high => high,
  };
}

/// A first draft, to correct against real cards.
const traits = [
  Trait(
    'trusts',
    'Trusts easily',
    'How easily do they trust people?',
    low:
        'Assumes people want something. Needs proof, more than once, '
        'before believing a promise.',
    medium: 'Gives people a fair chance, and watches what they do with it.',
    high: 'Takes people at their word and shares things early.',
  ),
  Trait(
    'closeness',
    'Comfortable being close',
    'How comfortable are they with emotional closeness?',
    low: 'Pulls back, jokes or changes the subject when things get personal.',
    medium: 'Opens up a little at a time, and needs some room afterward.',
    high: 'Likes being needed and says what they feel.',
  ),
  Trait(
    'loss',
    'Afraid of losing people',
    'How afraid are they of being left or replaced?',
    low: 'Silence and distance are just silence and distance.',
    medium: 'Notices when someone goes quiet, and may ask about it.',
    high:
        'Reads silence as rejection, looks for reassurance, and feels '
        'rivals as a threat.',
  ),
  Trait(
    'fair',
    'Plays fair',
    'How honest and fair are they, even when cheating would pay off?',
    low: 'Lies, cheats or uses people when it helps, and rarely feels bad.',
    medium: 'Mostly honest, with small lies when the truth costs too much.',
    high: "Won't lie or take advantage, even when it would be easy.",
  ),
  Trait(
    'worries',
    'Scares and worries easily',
    'How strongly do danger and worry affect them?',
    low: 'Stays calm in danger and shrugs things off quickly.',
    medium: 'Gets scared by real threats, and settles once they pass.',
    high: 'Sees what could go wrong first, and stays shaken for a long time.',
  ),
  Trait(
    'outgoing',
    'Outgoing',
    'How outgoing are they?',
    low: 'Speaks little, waits for others to start, and tires of company.',
    medium: 'Talks easily with people they know, and less with strangers.',
    high: 'Starts conversations, fills silences and gets energy from people.',
  ),
  Trait(
    'forgiving',
    'Forgiving',
    'How easily do they forgive?',
    low: 'Stays angry, remembers exactly what was said, and brings it up.',
    medium: 'Forgives after a real apology, but remembers.',
    high: 'Lets go of anger quickly and gives second chances.',
  ),
  Trait(
    'disciplined',
    'Disciplined',
    'How disciplined are they?',
    low: 'Acts on impulse, forgets plans and leaves things half done.',
    medium: 'Keeps the promises that matter and lets small things slide.',
    high: 'Plans ahead, keeps promises and resists temptation.',
  ),
  Trait(
    'curious',
    'Curious',
    'How open are they to new ideas and unusual things?',
    low: 'Prefers what they know, and is wary of strange requests.',
    medium: 'Tries new things with a good reason.',
    high: 'Asks questions, takes odd ideas seriously and tries them.',
  ),
  Trait(
    'loyal',
    'Loyal',
    'How much would they give up for their people?',
    low: 'Puts themselves first, even with friends.',
    medium: 'Helps their people when the cost is reasonable.',
    high: 'Takes real risks and losses for their people.',
  ),
  Trait(
    'ambitious',
    'Ambitious',
    'How much would they give up to get ahead?',
    low: 'Content with what they have. Status means little.',
    medium: 'Wants to do well, but not at any price.',
    high: 'Weighs most things by whether they help them get ahead.',
  ),
  Trait(
    'pace',
    'Physical pace',
    'How quickly are they comfortable with physical closeness?',
    low: 'Needs a long time and real trust before anything physical.',
    medium: 'Comfortable with physical closeness once they know someone.',
    high: 'At ease with physical closeness early on, when they want it.',
    adultsOnly: true,
  ),
];

/// The traits that apply to [card].
Iterable<Trait> traitsFor(CharacterCard card) =>
    traits.where((trait) => !trait.adultsOnly || !card.ageStatus.locked);

/// Where an answer about a character came from.
enum Evidence {
  /// The card says it in plain words.
  stated,

  /// The card suggests it.
  inferred,

  /// The user chose it, so nothing else may change it.
  user,
}

/// What is known about one trait. A null [level] means the card doesn't say.
class TraitReading {
  const TraitReading(
    this.level, {
    this.evidence = Evidence.inferred,
    this.quote = '',
    this.against = '',
  });

  final TraitLevel? level;
  final Evidence evidence;

  /// The card's own words behind the answer.
  final String quote;

  /// The card's own words that point the other way, when it disagrees.
  final String against;

  Map<String, Object?> toJson() => {
    'level': level?.name,
    'evidence': evidence.name,
    'quote': quote,
    'against': against,
  };

  static TraitReading fromJson(Map<String, Object?> json) => TraitReading(
    TraitLevel.values.asNameMap()[json['level']],
    evidence:
        Evidence.values.asNameMap()[json['evidence']] ?? Evidence.inferred,
    quote: json['quote'] as String? ?? '',
    against: json['against'] as String? ?? '',
  );
}

/// What was worked out about a character. It's kept apart from the card, which
/// never changes because of it.
/// An opening of the card, written the way every chat is.
class SortedOpening {
  const SortedOpening(this.text, {this.own = false});

  final String text;

  /// Whether the user changed it, so it's never sorted again.
  final bool own;
}

class Profile {
  const Profile({
    this.openings = const {},
    this.readings = const {},
    this.records = const {},
    this.asked = const {},
    this.starts = const {},
  });

  /// By trait id. A trait that isn't here hasn't been asked about yet.
  final Map<String, TraitReading> readings;

  /// The card's contents by section id.
  final Map<String, List<CardRecord>> records;

  /// The sections the importer has finished.
  final Set<String> asked;

  /// How things stand when a story begins, by which opening it starts with.
  /// Openings are often scenarios of their own, years apart.
  final Map<int, Facts> starts;

  /// Openings sorted into speech, actions, thoughts and directions. The card
  /// itself stays as it is.
  final Map<int, SortedOpening> openings;

  /// The openings to start chats with. Until the model has sorted one, its
  /// own marks decide, if they're clear. A sorted one only counts while it has
  /// exactly the card's words, wherever it came from.
  List<String> greetingsOf(CharacterCard card) => [
    for (final (index, text) in card.greetings.indexed)
      switch (openings[index]?.text) {
        final sorted? when wordsOf(sorted) == wordsOf(text) => sorted,
        _ => sortedByMarks(text) ?? text,
      },
  ];

  /// How many openings are sorted right away.
  static int sortedOf(CharacterCard card) => card.greetings.length.clamp(0, 12);

  /// Openings that get facts of their own. A few cards have dozens.
  static int openingsOf(CharacterCard card) =>
      card.greetings.length.clamp(1, 12);

  /// How many questions the importer asks about [card] in all.
  static int questionsFor(CharacterCard card) =>
      sheetSections.length +
      traitsFor(card).length +
      openingsOf(card) +
      sortedOf(card);

  /// How many of them are still open.
  int leftFor(CharacterCard card) =>
      sheetSections.where((section) => !asked.contains(section.id)).length +
      traitsFor(card).where((trait) => !readings.containsKey(trait.id)).length +
      [
        for (var at = 0; at < openingsOf(card); at++)
          if (!starts.containsKey(at)) at,
        for (var at = 0; at < sortedOf(card); at++)
          if (!openings.containsKey(at)) at,
      ].length;

  /// Whether the records can stand in for the card's own text.
  bool get replacesCard =>
      sheetSections.every((section) => asked.contains(section.id)) &&
      records.values.any((list) => list.any((record) => record.counts));

  Profile _copy({
    Map<String, TraitReading>? readings,
    Map<String, List<CardRecord>>? records,
    Set<String>? asked,
    Map<int, Facts>? starts,
    Map<int, SortedOpening>? openings,
  }) => Profile(
    openings: openings ?? this.openings,
    readings: readings ?? this.readings,
    records: records ?? this.records,
    asked: asked ?? this.asked,
    starts: starts ?? this.starts,
  );

  Profile withReading(String id, TraitReading reading) =>
      _copy(readings: {...readings, id: reading});

  Profile withRecords(String section, List<CardRecord> list) =>
      _copy(records: {...records, section: list});

  /// Adds what the importer [found], next to what the user wrote.
  Profile withSection(String section, List<CardRecord> found) => _copy(
    records: {
      ...records,
      section: [...?records[section], ...found],
    },
    asked: {...asked, section},
  );

  Profile withStart(int opening, Facts facts) =>
      _copy(starts: {...starts, opening: facts});

  Profile withOpening(int at, SortedOpening opening) =>
      _copy(openings: {...openings, at: opening});

  /// The same after the card's openings changed from [before] to [after]. What
  /// is known about an opening stays with its text.
  Profile withOpenings(List<String> before, List<String> after) => _copy(
    starts: {
      for (final (index, opening) in after.indexed)
        index: ?starts[before.indexOf(opening)],
    },
    openings: {
      for (final (index, opening) in after.indexed)
        index: ?openings[before.indexOf(opening)],
    },
  );

  /// Only the user's own answers, to read the card again from the beginning.
  Profile get ownOnly => Profile(
    readings: {
      for (final MapEntry(:key, :value) in readings.entries)
        if (value.evidence == Evidence.user) key: value,
    },
    records: {
      for (final MapEntry(:key, :value) in records.entries)
        key: [
          for (final record in value)
            if (record.own) record,
        ],
    },
    openings: {
      for (final MapEntry(:key, :value) in openings.entries)
        if (value.own) key: value,
    },
  );

  Map<String, Object?> toJson() => {
    'readings': readings.map((key, value) => MapEntry(key, value.toJson())),
    'records': records.map(
      (key, value) =>
          MapEntry(key, [for (final record in value) record.toJson()]),
    ),
    'asked': [...asked],
    'starts': starts.map((key, value) => MapEntry('$key', value)),
    'openings': {
      for (final MapEntry(:key, :value) in openings.entries)
        '$key': {'text': value.text, if (value.own) 'own': true},
    },
  };

  static Profile fromJson(Map<String, Object?> json) => Profile(
    openings: {
      if (json['openings'] case final Map<String, Object?> openings)
        for (final MapEntry(:key, :value) in openings.entries)
          if (value case {'text': final String text})
            int.parse(key): SortedOpening(text, own: value['own'] == true),
    },
    readings: {
      if (json['readings'] case final Map<String, Object?> readings)
        for (final MapEntry(:key, :value) in readings.entries)
          if (value is Map<String, Object?>) key: TraitReading.fromJson(value),
    },
    records: {
      if (json['records'] case final Map<String, Object?> records)
        for (final MapEntry(:key, :value) in records.entries)
          if (value is List)
            key: [
              for (final record in value)
                if (record is Map<String, Object?>) CardRecord.fromJson(record),
            ],
    },
    asked: {
      if (json['asked'] case final List<Object?> asked)
        ...asked.whereType<String>(),
    },
    starts: {
      // 0.4.0 only knew about the first opening.
      if (json['start'] case final Map<String, Object?> start)
        0: start.cast<String, String>(),
      if (json['starts'] case final Map<String, Object?> starts)
        for (final MapEntry(:key, :value) in starts.entries)
          if (value is Map<String, Object?>)
            int.parse(key): value.cast<String, String>(),
    },
  );
}

/// Whether [quote] is really in [text], apart from spacing and quote marks.
bool isQuoteFrom(String text, String quote) {
  final wanted = _plain(quote);
  return wanted.length >= 4 && _plain(text).contains(wanted);
}

String _plain(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[‘’]'), "'")
    .replaceAll(RegExp('["“”*]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
