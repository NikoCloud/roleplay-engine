import 'dart:convert';
import 'dart:typed_data';

import 'age_lock.dart';
import 'lorebook.dart';

/// A card that can't be used, with a reason a person can read.
class CardException implements Exception {
  const CardException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A character card. Its text is data: it can't change settings or rules.
class CharacterCard {
  CharacterCard._(this.raw, this.art) : _data = _dataOf(raw) {
    if (name.isEmpty) {
      throw const CardException("This card doesn't have a character name.");
    }
    if (ageStatus == AgeStatus.minor && hasSexualContent(_allText)) {
      throw const CardException(
        'This card has sexual content and someone who is, or may be, under '
        "18. It can't be imported.",
      );
    }
  }

  /// Reads a V1, V2 or V3 card from a PNG or JSON file.
  factory CharacterCard.fromBytes(Uint8List bytes) {
    if (_isPng(bytes)) {
      return CharacterCard._(_decode(_cardInPng(bytes)), bytes);
    }
    try {
      return CharacterCard._(_decode(utf8.decode(bytes)), null);
    } on FormatException {
      throw const CardException(
        "This file isn't a character card. Cards are PNG or JSON files.",
      );
    }
  }

  factory CharacterCard.fromJson(String json, {Uint8List? art}) =>
      CharacterCard._(_decode(json), art);

  /// Makes a new card, or a changed copy of [from] with its other fields kept.
  ///
  /// A character who was locked stays locked, whatever the new text says.
  factory CharacterCard.write({
    CharacterCard? from,
    Uint8List? art,
    String? name,
    String? description,
    String? personality,
    String? scenario,
    String? firstMessage,
    String? exampleMessages,
    List<String>? otherOpenings,
    List<String>? tags,
    String? systemPrompt,
    String? lastInstructions,
    String? creator,
    String? creatorNotes,
    String? version,
    LoreBook? lore,
  }) {
    final root = from == null
        ? <String, Object?>{
            'spec': 'chara_card_v3',
            'spec_version': '3.0',
            'data': <String, Object?>{},
          }
        : jsonDecode(from.raw) as Map<String, Object?>;
    final data = _dataIn(root);
    // Whatever isn't given stays as it was.
    for (final (field, value) in [
      ('name', name?.trim()),
      ('description', description),
      ('personality', personality),
      ('scenario', scenario),
      ('first_mes', firstMessage),
      ('mes_example', exampleMessages),
      ('alternate_greetings', otherOpenings),
      ('tags', tags),
      ('system_prompt', systemPrompt),
      ('post_history_instructions', lastInstructions),
      ('creator', creator),
      ('creator_notes', creatorNotes),
      ('character_version', version),
    ]) {
      if (value != null) data[field] = value;
    }
    if (lore != null) {
      final old = data['character_book'];
      data['character_book'] = {
        'extensions': <String, Object?>{},
        if (old is Map<String, Object?>) ...old,
        'entries': lore.entries,
      };
    }
    if (from != null && from.ageStatus.locked) {
      final extensions = data['extensions'];
      data['extensions'] = {
        if (extensions is Map<String, Object?>) ...extensions,
        _ourField: {_lockField: from.ageStatus.name},
      };
    }
    return CharacterCard._(jsonEncode(root), art ?? from?.art);
  }

  static const _ourField = 'reciprocal';

  /// What it was called before the app had its name.
  static const _oldField = 'roleplay_engine';
  static const _lockField = 'locked_as';

  /// The card's own JSON, unchanged.
  final String raw;

  /// The original picture file, or null when the card had none.
  final Uint8List? art;
  final Map<String, Object?> _data;

  /// The card's words about the character, with a heading for each part.
  /// This is what the importer reads and looks for quotes in.
  String get story => [
    for (final (title, text) in [
      ('Description', description),
      ('Personality', personality),
      ('Scenario', scenario),
      ('First message', firstMessage),
      ('Example messages', exampleMessages),
    ])
      if (text.isNotEmpty) '## $title\n$text',
  ].join('\n\n');

  String get name => _text('name');
  String get description => _text('description');
  String get personality => _text('personality');
  String get scenario => _text('scenario');
  String get firstMessage => _text('first_mes');
  String get exampleMessages => _text('mes_example');

  String get systemPrompt => _text('system_prompt');
  String get lastInstructions => _text('post_history_instructions');
  String get creator => _text('creator');
  String get creatorNotes => _text('creator_notes');
  String get version => _text('character_version');

  List<String> get tags => _list('tags');
  List<String> get otherOpenings => _list('alternate_greetings');

  /// Every opening the card offers, the main one first.
  List<String> get greetings => [
    if (firstMessage.isNotEmpty) firstMessage,
    ...otherOpenings,
  ];

  /// How the card's maker wants it written, for the model.
  String get instructions => [systemPrompt, lastInstructions]
      // Stands for another app's own instructions.
      .map((text) => text.replaceAll('{{original}}', '').trim())
      .where((text) => text.isNotEmpty)
      .join('\n\n');

  /// The card's own book, with the entries that are off or can't be used.
  late final LoreBook book =
      LoreBook.read(_data['character_book']) ?? const LoreBook();

  late final List<LoreEntry> lorebook = book.usable;

  /// The stricter of what the card says now and what it was locked as.
  late final AgeStatus ageStatus = () {
    var strictest = ageStatusOf(_allText);
    for (final field in const [_ourField, _oldField]) {
      final before = switch (_data['extensions']) {
        final Map<String, Object?> all => switch (all[field]) {
          {_lockField: final String name} =>
            AgeStatus.values.asNameMap()[name] ?? AgeStatus.unclear,
          _ => AgeStatus.adult,
        },
        _ => AgeStatus.adult,
      };
      if (before.index > strictest.index) strictest = before;
    }
    return strictest;
  }();

  /// Every word on the card, so nothing about age hides in a side field.
  String get _allText {
    final out = StringBuffer();
    void add(Object? value) {
      switch (value) {
        case final Map<String, Object?> map:
          for (final MapEntry(:key, :value) in map.entries) {
            // Keeps "age": 16 readable as an age.
            out.write('$key: ');
            add(value);
          }
        case final List<Object?> list:
          list.forEach(add);
        case null:
          break;
        default:
          out.writeln(value);
      }
    }

    add(_data);
    return out.toString();
  }

  String _text(String key) {
    final value = _data[key];
    return value is String ? value.trim() : '';
  }

  List<String> _list(String key) => [
    if (_data[key] case final List<Object?> list)
      for (final text in list)
        if (text is String && text.trim().isNotEmpty) text.trim(),
  ];

  static String _decode(String json) {
    // Some editors put an invisible mark at the start of the file.
    return json.startsWith('\uFEFF') ? json.substring(1) : json;
  }

  static Map<String, Object?> _dataIn(Map<String, Object?> root) {
    final data = root['data'];
    return data is Map<String, Object?> ? data : root;
  }

  static Map<String, Object?> _dataOf(String raw) {
    try {
      final root = jsonDecode(raw);
      if (root is Map<String, Object?>) {
        return _dataIn(root);
      }
    } on FormatException {
      // Falls through to the same message.
    }
    throw const CardException("This card is damaged and can't be read.");
  }

  static const _pngStart = [137, 80, 78, 71, 13, 10, 26, 10];

  static bool _isPng(Uint8List bytes) {
    if (bytes.length < 8) return false;
    for (var i = 0; i < 8; i++) {
      if (bytes[i] != _pngStart[i]) return false;
    }
    return true;
  }

  static String _cardInPng(Uint8List bytes) {
    final view = ByteData.sublistView(bytes);
    final found = <String, String>{};
    var at = 8;
    while (at + 12 <= bytes.length) {
      final length = view.getUint32(at);
      final end = at + 8 + length;
      if (end + 4 > bytes.length) break;
      final type = latin1.decode(Uint8List.sublistView(bytes, at + 4, at + 8));
      if (type == 'tEXt' || type == 'iTXt') {
        final chunk = Uint8List.sublistView(bytes, at + 8, end);
        final split = chunk.indexOf(0);
        if (split > 0) {
          final key = latin1.decode(chunk.sublist(0, split)).toLowerCase();
          final body = type == 'tEXt'
              ? chunk.sublist(split + 1)
              : _internationalText(chunk, split);
          if (body != null) {
            found[key] = latin1.decode(body);
          }
        }
      }
      at = end + 4;
    }
    // V3 is stored next to an older copy, so it wins.
    final encoded = found['ccv3'] ?? found['chara'];
    if (encoded == null) {
      throw const CardException(
        'This picture has no character inside. Apps and sites sometimes '
        'remove it, so try the original file.',
      );
    }
    try {
      final clean = encoded.replaceAll(RegExp(r'\s'), '');
      return utf8.decode(base64.decode(base64.normalize(clean)));
    } on FormatException {
      throw const CardException("This card is damaged and can't be read.");
    }
  }

  static Uint8List? _internationalText(Uint8List chunk, int split) {
    if (split + 3 > chunk.length || chunk[split + 1] != 0) return null;
    final language = chunk.indexOf(0, split + 3);
    if (language < 0) return null;
    final translated = chunk.indexOf(0, language + 1);
    return translated < 0 ? null : chunk.sublist(translated + 1);
  }
}
