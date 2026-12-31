/// A fact that is only told to the model when it comes up.
class LoreEntry {
  const LoreEntry({
    required this.name,
    required this.content,
    this.keys = const [],
    this.alsoNeeds = const [],
    this.always = false,
    this.caseSensitive = false,
    this.order = 0,
  });

  /// Null when the entry is off, empty or can't be used.
  static LoreEntry? fromJson(Object? json) {
    if (json is! Map || json['enabled'] == false) return null;
    final content = json['content'];
    if (content is! String || content.contains('@@dont_activate')) return null;
    final text = content
        .split('\n')
        // V3 cards put instructions for the app in lines like "@@depth 4".
        .where((line) => !line.startsWith('@@'))
        .join('\n')
        .trim();
    if (text.isEmpty) return null;
    List<String> words(String field) => switch (json[field]) {
      final List<Object?> list => [
        for (final word in list)
          if (word is String && word.trim().isNotEmpty) word.trim(),
      ],
      _ => const [],
    };
    // Patterns from a stranger's card could freeze the app, so they're skipped.
    final keys = json['use_regex'] == true ? const <String>[] : words('keys');
    final always = json['constant'] == true;
    if (keys.isEmpty && !always) return null;
    final name = [
      json['name'],
      json['comment'],
    ].whereType<String>().where((name) => name.trim().isNotEmpty);
    return LoreEntry(
      name: name.isEmpty ? (keys.firstOrNull ?? 'Always on') : name.first,
      content: text,
      keys: keys,
      alsoNeeds: json['selective'] == true ? words('secondary_keys') : const [],
      always: always,
      caseSensitive: json['case_sensitive'] == true,
      order: switch (json['insertion_order']) {
        final num order => order.toInt(),
        _ => 0,
      },
    );
  }

  final String name;
  final String content;
  final List<String> keys;
  final List<String> alsoNeeds;
  final bool always;
  final bool caseSensitive;
  final int order;

  bool comesUpIn(String text) =>
      always ||
      keys.any((key) => _has(text, key)) &&
          (alsoNeeds.isEmpty || alsoNeeds.any((key) => _has(text, key)));

  /// Whole words only, so "art" doesn't come up in "heart".
  bool _has(String text, String key) => RegExp(
    '(?<!\\w)${RegExp.escape(key)}(?!\\w)',
    caseSensitive: caseSensitive,
  ).hasMatch(text);
}

/// The entries that belong in the next prompt, in the card's own order.
List<LoreEntry> loreFor(
  List<LoreEntry> entries,
  String recentText, {
  int limit = 8000,
}) {
  final up = [
    for (final entry in entries)
      if (entry.comesUpIn(recentText)) entry,
  ];
  // When there's too much, what's always true and what's ordered last matter
  // most.
  final ranked = [...up]
    ..sort(
      (a, b) => a.always != b.always
          ? (a.always ? -1 : 1)
          : b.order.compareTo(a.order),
    );
  final kept = <LoreEntry>{};
  var size = 0;
  for (final entry in ranked) {
    if (size + entry.content.length > limit) continue;
    size += entry.content.length;
    kept.add(entry);
  }
  return up.where(kept.contains).toList()
    ..sort((a, b) => a.order.compareTo(b.order));
}

/// A book of entries, in the format character cards use for theirs.
class LoreBook {
  const LoreBook({this.name = '', this.entries = const []});

  factory LoreBook.fromJson(Map<String, Object?> json) => LoreBook(
    name: json['name'] as String? ?? '',
    entries: [
      if (json['entries'] case final List<Object?> list)
        ...list.whereType<Map<String, Object?>>(),
    ],
  );

  /// Reads a World Info file, a V3 lorebook or the book on a character card.
  /// Null when [json] is something else.
  static LoreBook? read(Object? json, {String name = ''}) {
    if (json is! Map<String, Object?>) return null;
    final data = json['data'];
    if (data is Map<String, Object?>) {
      return read(data['character_book'] ?? data, name: name);
    }
    if (json['character_book'] case final Map<String, Object?> book) {
      return read(book, name: name);
    }
    final title = switch (json['name']) {
      final String own when own.trim().isNotEmpty => own.trim(),
      _ => name,
    };
    return switch (json['entries']) {
      final List<Object?> _ => LoreBook(
        name: title,
        entries: LoreBook.fromJson({'entries': json['entries']}).entries,
      ),
      final Map<String, Object?> entries => LoreBook(
        name: title,
        entries: [
          for (final entry in entries.values)
            if (entry is Map<String, Object?>) _fromWorldInfo(entry),
        ],
      ),
      _ => null,
    };
  }

  final String name;

  /// Kept as they came, so nothing this app doesn't know gets lost.
  final List<Map<String, Object?>> entries;

  Map<String, Object?> toJson() => {'name': name, 'entries': entries};

  /// The ones that are on and can be used.
  List<LoreEntry> get usable => [
    for (final entry in entries) ?LoreEntry.fromJson(entry),
  ];

  static const _worldInfo = {
    'keys': 'key',
    'secondary_keys': 'keysecondary',
    'content': 'content',
    'comment': 'comment',
    'constant': 'constant',
    'insertion_order': 'order',
    'case_sensitive': 'caseSensitive',
  };

  static Map<String, Object?> _fromWorldInfo(Map<String, Object?> entry) => {
    for (final MapEntry(key: ours, value: theirs) in _worldInfo.entries)
      ours: ?entry[theirs],
    'enabled': entry['disable'] != true,
    // 1 and 2 mean "only without these words", which isn't supported.
    'selective':
        entry['selective'] != false &&
        !const [1, 2].contains(entry['selectiveLogic']),
    'extensions': {'world_info': entry},
  };

  /// The same book as a World Info file, which other apps can open.
  Map<String, Object?> toWorldInfo() => {
    'name': name,
    'entries': {
      for (final (index, entry) in entries.indexed)
        '$index': {
          if (entry['extensions'] case {
            'world_info': final Map<String, Object?> original,
          })
            ...original,
          for (final MapEntry(key: ours, value: theirs) in _worldInfo.entries)
            theirs: ?entry[ours],
          'uid': index,
          'comment': entry['comment'] ?? entry['name'] ?? '',
          'disable': entry['enabled'] == false,
          'selective': entry['selective'] == true,
        },
    },
  };
}
