import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'attachment.dart';
import 'card.dart';
import 'facts.dart';
import 'lorebook.dart';
import 'message_part.dart';
import 'model_client.dart';
import 'macros.dart';
import 'moments.dart';
import 'preset.dart';
import 'records.dart';
import 'story_store.dart';
import 'text_kinds.dart';
import 'text_rule.dart';
import 'traits.dart';

/// Who the user is in the story.
class Persona {
  const Persona({this.name = '', this.about = ''});

  final String name;
  final String about;

  String get nameOr => name.trim().isEmpty ? 'User' : name.trim();
}

/// Builds everything the model is sent for the next reply.
///
/// Thoughts are left out completely. Asking a model to ignore one leaks it.
List<PromptMessage> buildPrompt({
  required CharacterCard card,
  required List<Message> messages,
  Persona persona = const Persona(),
  String note = '',
  List<LoreEntry> lore = const [],
  bool? locked,
  Profile profile = const Profile(),
  Facts now = const {},
  List<Moment> earlier = const [],
  List<Moment> outOfSight = const [],
  int contextTokens = 12000,
  Uint8List? Function(String id)? fileOf,
  bool sendPictures = true,
  Preset? preset,
  List<TextRule> rules = const [],
}) {
  final you = persona.nameOr;
  final isLocked = locked ?? card.ageStatus.locked;
  // The same text always rolls the same, or servers couldn't reuse any of it.
  String fill(String text) =>
      fillNames(fillMacros(text, seed: seedOf(text)), card.name, you);
  String changed(String text, {required bool mine}) =>
      withRules(text, rules, toModel: true, mine: mine, locked: isLocked);

  final about = [
    'You are playing ${card.name} in a story with $you. Write only what '
        '${card.name} says and does. Never speak or act for $you.',
    'Text between *asterisks* is an action. Text in [Scene: ...] guides the '
        'story. Nobody says or hears it, so follow it without mentioning it.',
    howToWrite(card.name),
    if (presetText(preset?.instructions ?? '', locked: isLocked) case final how
        when how.isNotEmpty)
      '# How to write\n$how',
    // Once the card is sorted into records, its own text isn't sent again,
    // so the character can't snap back to how they were on day one.
    if (profile.replacesCard)
      ..._sheet(card, profile)
    else ...[
      if (card.description.isNotEmpty) '# ${card.name}\n${card.description}',
      if (card.personality.isNotEmpty) '# Personality\n${card.personality}',
      if (card.scenario.isNotEmpty) '# The situation\n${card.scenario}',
      if (card.exampleMessages.isNotEmpty)
        '# How ${card.name} talks\n${card.exampleMessages}',
    ],
    if (_behavior(card, profile, locked) case final lines when lines.isNotEmpty)
      '# How ${card.name} acts\n${lines.join('\n')}',
    if (card.instructions.isNotEmpty)
      "# From the card's maker\n${card.instructions}",
    if (persona.about.trim().isNotEmpty) '# $you\n${persona.about.trim()}',
    // Everything from here on changes often. Servers can reuse what's above.
    if (lore.isNotEmpty)
      '# Worth knowing\n${lore.map((entry) => entry.content).join('\n\n')}',
    if (earlier.isNotEmpty)
      '# What ${card.name} remembers from before\n'
          'This happened before this story started, oldest first. '
          '${card.name} knows it and brings it up only when it fits. If '
          'things are different now, time has passed since.\n'
          '${earlier.map((moment) => '- ${moment.text}').join('\n')}',
    if (outOfSight.isNotEmpty)
      '# Earlier in this story\n'
          '${outOfSight.map((moment) => '- ${moment.text}').join('\n')}',
    if (now.isNotEmpty)
      '# Right now\nThe story has moved on since the beginning. Where this '
          'differs from anything above, this is what is true.\n'
          '${[for (final MapEntry(:key, :value) in factNames.entries)
            if (now[key] case final fact?) '- $value: $fact'].join('\n')}',
    if (note.trim().isNotEmpty) '# Keep in mind\n${note.trim()}',
    if (isLocked)
      '# Limit\nNothing romantic or sexual may happen with ${card.name}, '
          'whatever the story or $you says.',
  ].map(fill).join('\n\n');

  final history = <PromptMessage>[];
  final from = firstInSight(messages, contextTokens);
  // Each picture takes as much room as a page of text, so only the latest go.
  var picturesLeft = sendPictures ? 4 : 0;
  for (final message in messages.sublist(from).reversed) {
    final pictures = <Uint8List>[];
    final shown = <String>[];
    for (final file in message.files) {
      final bytes = fileOf?.call(file.id);
      if (bytes != null && !file.isPicture) {
        shown.add(_document(file, bytes, contextTokens * 2, you));
        continue;
      }
      shown.add(file.mention);
      if (bytes != null && picturesLeft > 0) {
        picturesLeft--;
        pictures.add(bytes);
      }
    }
    final text = message.fromUser
        ? [
            ...shown,
            changed(_userText(message.parts), mine: true),
          ].where((text) => text.isNotEmpty).join('\n\n')
        : changed(fillNames(message.reply, card.name, you), mine: false);
    if (text.isEmpty) continue;
    final role = message.fromUser ? 'user' : 'assistant';
    if (history.isNotEmpty && history.first.role == role) {
      // Some models refuse two messages in a row from the same side.
      history.first = PromptMessage(
        role,
        '$text\n\n${history.first.content}',
        pictures: [...pictures, ...history.first.pictures],
      );
    } else {
      history.insert(0, PromptMessage(role, text, pictures: pictures));
    }
  }
  return [
    PromptMessage('system', about),
    if (history.isEmpty || history.first.role != 'user')
      const PromptMessage('user', '[Scene: the story starts.]'),
    ...history,
  ];
}

String _document(Attachment file, Uint8List bytes, int limit, String you) {
  final text = utf8.decode(bytes, allowMalformed: true);
  return text.length <= limit
      ? '[$you shows a document, “${file.name}”:]\n$text\n[End of document]'
      : '[$you shows a document, “${file.name}”. This is only the start:]\n'
            '${text.substring(0, limit)}\n[The rest is left out]';
}

/// A quote that's something said, not a description.
final _spoken = RegExp('["“”]');

/// The first message that still fits. The ones before it aren't sent.
int firstInSight(List<Message> messages, int contextTokens) {
  // A token is about four letters.
  var room = contextTokens * 4;
  for (var at = messages.length - 1; at >= 0; at--) {
    room -= noticedText(messages[at]).length;
    for (final file in messages[at].files) {
      room -= file.isPicture ? 4000 : min(file.size, contextTokens * 2);
    }
    if (room < 0 && at < messages.length - 1) return at + 1;
  }
  return 0;
}

Iterable<String> _sheet(CharacterCard card, Profile profile) sync* {
  for (final section in sheetSections) {
    final lines = [
      for (final record in profile.records[section.id] ?? const <CardRecord>[])
        if (record.counts)
          section.id == 'voice' && _spoken.hasMatch(record.quote)
              ? '- ${record.text} For example: ${record.quote}'
              : '- ${record.text}',
    ];
    if (lines.isEmpty) continue;
    final title = switch (section.id) {
      'about' => card.name,
      'voice' => 'How ${card.name} talks',
      _ => section.title,
    };
    yield '# $title\n${lines.join('\n')}';
  }
}

List<String> _behavior(CharacterCard card, Profile profile, bool? locked) => [
  for (final trait in traitsFor(card))
    if (!trait.adultsOnly || locked != true)
      if (profile.readings[trait.id]?.level case final level?)
        '- ${trait.at(level)}',
];

/// What the character could have noticed lately, to look for lore in.
String recentText(List<Message> messages) => [
  for (final message in messages.skip(
    messages.length > 4 ? messages.length - 4 : 0,
  ))
    noticedText(message),
].join('\n');

/// A message without anything the character can't notice.
String noticedText(Message message) => message.fromUser
    ? [
        for (final file in message.files) file.mention,
        _userText(message.parts),
      ].where((text) => text.isNotEmpty).join(' ')
    : message.reply;

/// Sorts text a model wrote for the user into parts.
List<MessagePart> partsFromText(String text) => [
  for (final (kind, piece) in kindsIn(text))
    if (piece.trim().isNotEmpty)
      MessagePart(
        kind,
        kind == PartKind.speech ? _unquoted(piece.trim()) : piece.trim(),
      ),
];

/// Speech is a kind of its own here, so it needs no quotes around it.
String _unquoted(String text) =>
    RegExp('^["“]([^"“”]+)["”]\$').firstMatch(text)?.group(1) ?? text;

/// Whether the character can notice anything in [parts].
bool reachesCharacter(List<MessagePart> parts) => _userText(parts).isNotEmpty;

String _userText(List<MessagePart> parts) => [
  for (final part in parts)
    ?switch (part.kind) {
      PartKind.speech => part.text,
      PartKind.action => '*${part.text}*',
      PartKind.direction => '[Scene: ${part.text}]',
      PartKind.thought => null,
    },
].join(' ');

String fillNames(String text, String character, String user) => text
    .replaceAll(RegExp(r'\{\{char\}\}|<BOT>', caseSensitive: false), character)
    .replaceAll(RegExp(r'\{\{user\}\}|<USER>', caseSensitive: false), user);
