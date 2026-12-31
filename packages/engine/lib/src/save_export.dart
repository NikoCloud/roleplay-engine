import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'attachment.dart';
import 'card.dart';
import 'moments.dart';
import 'prompt.dart';
import 'save_file.dart';
import 'story_store.dart';
import 'traits.dart';

const _tooBig = 40 * 1024 * 1024;

/// A save as files, the way a camera writes a picture and a note next to it.
///
/// The conversation is a SillyTavern chat with nothing of ours in it, so other
/// apps can read it. The layer is everything only this app knows: the card,
/// what was worked out, and the user's thoughts.
class SaveExport {
  SaveExport(this.save, {required this.user})
    : card = save.card!,
      _lines = _linesOf(save.messages, save.card!.name, user);

  final SaveFile save;
  final CharacterCard card;

  /// What the user is called in the conversation.
  final String user;

  /// Each message as others see it, or null when there's nothing to see.
  final List<_Line?> _lines;

  /// The same for both files, without an ending. The id at the end keeps
  /// saves from different devices apart.
  String get fileName {
    final name = '${card.name} - ${save.name}'
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^\.+'), '');
    final short = name.length > 80 ? name.substring(0, 80).trimRight() : name;
    return '$short - ${save.id.substring(0, _idLength)}';
  }

  static const _idLength = 16;

  /// Stands for what was said and by whom, so it stays the same when another
  /// app only changes the rest of the file.
  static String _printOf(List<Map<String, Object?>> lines) =>
      SaveFile.fingerprint(
        jsonEncode([
          for (final line in lines) [line['is_user'] == true, line['mes']],
        ]),
      );

  String get conversation {
    final date = save.made.toUtc().toIso8601String();
    return [
      const {
        'chat_metadata': <String, Object?>{},
        'user_name': 'unused',
        'character_name': 'unused',
      },
      for (final (index, line) in _lines.indexed)
        if (line != null)
          {
            'name': line.fromUser ? user : card.name,
            'is_user': line.fromUser,
            'is_system': false,
            'send_date': date,
            'mes': line.text,
            'extra': <String, Object?>{},
            if (!line.fromUser) ...{
              'swipe_id': save.messages[index].active,
              'swipes': line.versions,
              'swipe_info': [
                for (final _ in line.versions)
                  {'send_date': date, 'extra': <String, Object?>{}},
              ],
            },
          },
    ].map(jsonEncode).join('\n');
  }

  String get layer {
    final counting = {...momentsIn(save.messages, save.moments)};
    return const JsonEncoder.withIndent(' ').convert({
      'format': _format,
      'version': _version,
      ...save.toJson()..remove('messages'),
      'id': save.id,
      'conversation': _printOf(_linesIn(utf8.encode(conversation)) ?? const []),
      'user': user,
      'character': _withoutPictures(card),
      'sheet': save.sheet.toJson(),
      // What the conversation can't show, such as thoughts.
      'messages': [
        for (final (index, message) in save.messages.indexed)
          if (_lines[index] == null || !_restores(_lines[index]!, message))
            {'at': index + 1, 'message': message.toJson()},
      ],
      if (save.files.isNotEmpty)
        'files': [
          for (final file in save.files)
            {
              'name': file.name,
              'picture': file.isPicture,
              'data': base64Encode(file.bytes),
            },
        ],
      'moments': [
        for (final moment in save.moments)
          {...SaveFile.momentJson(moment), 'counts': counting.contains(moment)},
      ],
    });
  }

  /// Both files in one, so they can't get separated.
  Uint8List get zip => ZipEncoder().encodeBytes(
    Archive()
      ..add(ArchiveFile.string('$fileName.jsonl', conversation))
      ..add(ArchiveFile.string('$fileName.json', layer)),
  );

  static const _format = 'reciprocal-layer';

  /// From before the app had its name.
  static const _oldFormat = 'roleplay-engine-layer';
  static const _version = 1;

  static bool _restores(_Line line, Message message) =>
      jsonEncode(line.toMessage(0).toJson()) == jsonEncode(message.toJson());

  static List<_Line?> _linesOf(
    List<Message> messages,
    String character,
    String user,
  ) => [for (final message in messages) _Line.of(message, character, user)];

  /// Whether [bytes] are a save, or one of its files.
  static bool isSave(Uint8List bytes) =>
      _isZip(bytes) || _layerIn(bytes) != null || _linesIn(bytes) != null;

  /// Opens zips and loose files, and puts those that belong together back
  /// together. A conversation from another app is fine too.
  static List<SaveFile> open(List<({String name, Uint8List bytes})> files) {
    if (files.any((file) => file.bytes.length > _tooBig)) {
      throw const SaveException('That file is too big to be a save.');
    }
    final layers = <({String name, Map<String, Object?> json})>[];
    final talks = <_Talk>[];
    for (final file in [
      for (final file in files)
        if (_isZip(file.bytes)) ..._unzip(file.bytes) else file,
    ]) {
      final name = file.name.replaceAll(RegExp(r'\.[a-z]+$'), '');
      if (_layerIn(file.bytes) case final json?) {
        layers.add((name: name, json: json));
      } else if (_linesIn(file.bytes) case final lines?) {
        talks.add((name: name, lines: lines, print: _printOf(lines)));
      }
    }
    if (layers.isEmpty && talks.isEmpty) {
      throw const SaveException(
        "This file isn't a save or a SillyTavern chat.",
      );
    }
    if (layers.any(
      (layer) => switch (layer.json['version']) {
        final int version => version > _version,
        _ => false,
      },
    )) {
      throw const SaveException(
        'This save was made by a newer version of the app.',
      );
    }
    try {
      return [
        for (final layer in layers)
          _together(layer.json, _takeFor(layer, talks)),
        // Conversations nothing belongs to, such as another app's.
        for (final talk in talks) _alone(talk),
      ];
    } catch (_) {
      // Anyone can write a file, so anything in it can be wrong.
      throw const SaveException("This save is damaged and can't be opened.");
    }
  }

  /// Takes the conversation that belongs to [layer] out of [talks]. What was
  /// said decides. The id in the name only helps when that was changed.
  static List<Message>? _takeFor(
    ({String name, Map<String, Object?> json}) layer,
    List<_Talk> talks,
  ) {
    final id = '${layer.json['id']}';
    bool named(_Talk talk) =>
        id.length >= _idLength &&
        talk.name.contains(id.substring(0, _idLength));
    bool same(_Talk talk) => talk.print == layer.json['conversation'];
    final found =
        talks.where((talk) => same(talk) && named(talk)).firstOrNull ??
        talks.where(same).firstOrNull ??
        talks.where(named).firstOrNull;
    if (found == null) return null;
    talks.remove(found);
    return _read(found.lines).$1;
  }

  static SaveFile _alone(_Talk talk) {
    final (messages, character) = _read(talk.lines);
    return SaveFile(
      name: SaveFile.short(talk.name, 120),
      made: _dateOf(talk.lines),
      messages: [
        for (final (index, message) in messages.indexed)
          Message.fromJson(message.toJson(), id: index + 1),
      ],
      characterName: character,
    );
  }

  static SaveFile _together(Map<String, Object?> layer, List<Message>? seen) {
    final card = CharacterCard.fromJson(jsonEncode(layer['character']));
    final user = layer['user'] as String? ?? '';
    final messages = seen ?? <Message>[];
    if (seen != null) {
      final originals = [
        for (final item in _maps(layer['messages']))
          (
            at: item['at']! as int,
            message: Message.fromJson(item['message']! as Map<String, Object?>),
          ),
      ]..sort((a, b) => a.at - b.at);
      for (final (:at, :message) in originals) {
        final shown = _Line.of(message, card.name, user);
        if (shown == null) {
          if (at >= 1 && at <= messages.length + 1) {
            messages.insert(at - 1, message);
          }
        } else if (at >= 1 && at <= messages.length) {
          // A line changed in another app keeps the change.
          final now = _Line.of(messages[at - 1], card.name, user);
          if (now == shown) messages[at - 1] = message;
        }
      }
    }
    return SaveFile.fromJson(
      {
        ...layer,
        'messages': [for (final message in messages) message.toJson()],
        // Without the conversation, nothing can show which ones still count.
        'moments': [
          for (final moment in _maps(layer['moments']))
            if (seen != null)
              moment
            else if (moment['counts'] == true)
              {'text': moment['text'], 'from': moment['from']},
        ],
      },
      card: card,
      sheet: switch (layer['sheet']) {
        final Map<String, Object?> sheet => Profile.fromJson(sheet),
        _ => const Profile(),
      },
      files: [
        for (final file in _maps(layer['files']))
          if (base64Decode(file['data']! as String) case final bytes)
            if (file['picture'] != true)
              NewFile.document(file['name']! as String, utf8.decode(bytes))
            else if (isPictureFile(bytes))
              NewFile.picture(file['name']! as String, bytes),
      ],
    );
  }

  static (List<Message>, String?) _read(List<Map<String, Object?>> lines) {
    String? character;
    final messages = <Message>[];
    for (final line in lines) {
      if (line['is_system'] == true) continue;
      final text = _textOf(line['mes']);
      if (text == null || text.trim().isEmpty) continue;
      if (line['is_user'] == true) {
        final parts = partsFromText(text);
        if (parts.isNotEmpty) messages.add(Message.user(parts));
        continue;
      }
      if (line['name'] case final String name when name.trim().isNotEmpty) {
        character ??= name.trim();
      }
      final versions = switch (line['swipes']) {
        final List<Object?> swipes => [for (final it in swipes) _textOf(it)],
        _ => <String?>[],
      };
      final active = line['swipe_id'];
      if (active is int && active >= 0 && active < versions.length) {
        // The message itself is what's shown, also after an edit.
        versions[active] = text;
        messages.add(
          Message.character([
            for (final version in versions) version ?? '',
          ], active: active),
        );
      } else {
        messages.add(Message.character([text]));
      }
    }
    if (messages.isEmpty && lines.isNotEmpty) {
      throw const FormatException('Nobody said anything.');
    }
    return (messages, character);
  }

  /// Chub wraps each text in an object.
  static String? _textOf(Object? value) => switch (value) {
    final String text => text,
    {'message': final String text} => text,
    _ => null,
  };

  static DateTime _dateOf(List<Map<String, Object?>> lines) =>
      switch (lines.last['send_date']) {
        final String date => DateTime.tryParse(date) ?? DateTime.now(),
        final int time => DateTime.fromMillisecondsSinceEpoch(time),
        _ => DateTime.now(),
      };

  static Iterable<Map<String, Object?>> _maps(Object? list) =>
      (list as List<Object?>? ?? const []).cast<Map<String, Object?>>();

  static bool _isZip(Uint8List bytes) =>
      bytes.length > 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4b &&
      bytes[2] == 3 &&
      bytes[3] == 4;

  static Iterable<({String name, Uint8List bytes})> _unzip(
    Uint8List bytes,
  ) sync* {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const SaveException("This zip is damaged and can't be opened.");
    }
    var room = _tooBig;
    for (final file in zip.take(50)) {
      final name = file.name.split(RegExp(r'[/\\]')).last;
      if (!file.isFile || !name.contains(RegExp(r'\.jsonl?$'))) continue;
      // A small zip can unpack into something huge.
      room -= file.size;
      if (room < 0) {
        throw const SaveException('That file is too big to be a save.');
      }
      yield (name: name, bytes: file.readBytes() ?? Uint8List(0));
    }
  }

  static String? _decode(Uint8List bytes) {
    try {
      final text = utf8.decode(bytes);
      return text.startsWith('\uFEFF') ? text.substring(1) : text;
    } on FormatException {
      return null;
    }
  }

  static Map<String, Object?>? _layerIn(Uint8List bytes) {
    try {
      return switch (jsonDecode(_decode(bytes) ?? '')) {
        final Map<String, Object?> json
            when const [_format, _oldFormat].contains(json['format']) =>
          json,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  /// The messages of a SillyTavern chat, or null when it isn't one.
  static List<Map<String, Object?>>? _linesIn(Uint8List bytes) {
    final lines = <Map<String, Object?>>[];
    var header = false;
    for (final line in const LineSplitter().convert(_decode(bytes) ?? '')) {
      if (line.trim().isEmpty) continue;
      try {
        final json = jsonDecode(line);
        if (json is! Map<String, Object?>) return null;
        if (json.containsKey('mes')) {
          lines.add(json);
        } else if (!header && lines.isEmpty) {
          if (!json.containsKey('chat_metadata') &&
              !json.containsKey('user_name')) {
            return null;
          }
          header = true;
        }
      } on FormatException {
        return null;
      }
    }
    return header && lines.isNotEmpty ? lines : null;
  }

  /// The card's JSON. Some V3 cards carry whole pictures in it.
  static Map<String, Object?> _withoutPictures(CharacterCard card) {
    final root = jsonDecode(card.raw) as Map<String, Object?>;
    bool isPicture(Object? value) =>
        value is String && value.startsWith('data:');
    for (final part in [root, root['data']]) {
      if (part is! Map<String, Object?>) continue;
      if (isPicture(part['avatar'])) part.remove('avatar');
      if (part['assets'] case final List<Object?> assets) {
        part['assets'] = [
          for (final asset in assets)
            if (!(asset is Map && isPicture(asset['uri']))) asset,
        ];
      }
    }
    return root;
  }
}

typedef _Talk = ({String name, List<Map<String, Object?>> lines, String print});

/// One message the way another app sees it.
class _Line {
  const _Line(this.fromUser, this.text, this.versions, this.active);

  /// Null when nobody else could see it, such as a thought.
  static _Line? of(Message message, String character, String user) {
    String fill(String text) => fillNames(text, character, user);
    final text = fill(noticedText(message));
    if (message.fromUser && text.trim().isEmpty) return null;
    return _Line(message.fromUser, text, [
      for (final version in message.versions) fill(version),
    ], message.active);
  }

  final bool fromUser;
  final String text;
  final List<String> versions;
  final int active;

  Message toMessage(int id) => fromUser
      ? Message.user(partsFromText(text), id: id)
      : Message.character(versions, active: active, id: id);

  @override
  bool operator ==(Object other) =>
      other is _Line &&
      other.fromUser == fromUser &&
      _plain(other.text) == _plain(text) &&
      other.active == active &&
      other.versions.join('\u0000') == versions.join('\u0000');

  @override
  int get hashCode => Object.hash(fromUser, _plain(text), active);

  /// Reading a line back can move the spaces around *actions*.
  static String _plain(String text) => text.replaceAll(RegExp(r'\s+'), '');
}
