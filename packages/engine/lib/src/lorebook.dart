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
