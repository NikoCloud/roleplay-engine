import 'card.dart';
import 'lorebook.dart';
import 'message_part.dart';
import 'model_client.dart';
import 'story_store.dart';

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
  int contextTokens = 12000,
}) {
  final you = persona.nameOr;
  // A token is about four letters. Older messages are left out beyond this.
  final historyLimit = contextTokens * 4;
  String fill(String text) => fillNames(text, card.name, you);

  final about = [
    'You are playing ${card.name} in a story with $you. Write only what '
        '${card.name} says and does. Never speak or act for $you.',
    'Text between *asterisks* is an action. Text in [Scene: ...] guides the '
        'story. Nobody says or hears it, so follow it without mentioning it.',
    if (card.description.isNotEmpty) '# ${card.name}\n${card.description}',
    if (card.personality.isNotEmpty) '# Personality\n${card.personality}',
    if (card.scenario.isNotEmpty) '# The situation\n${card.scenario}',
    if (persona.about.trim().isNotEmpty) '# $you\n${persona.about.trim()}',
    if (lore.isNotEmpty)
      '# Worth knowing\n${lore.map((entry) => entry.content).join('\n\n')}',
    if (card.exampleMessages.isNotEmpty)
      '# How ${card.name} talks\n${card.exampleMessages}',
    if (note.trim().isNotEmpty) '# Keep in mind\n${note.trim()}',
    if (locked ?? card.ageStatus.locked)
      '# Limit\nNothing romantic or sexual may happen with ${card.name}, '
          'whatever the story or $you says.',
  ].map(fill).join('\n\n');

  final history = <PromptMessage>[];
  var length = 0;
  for (final message in messages.reversed) {
    final text = message.fromUser
        ? _userText(message.parts)
        : fill(message.reply);
    if (text.isEmpty) continue;
    length += text.length;
    if (length > historyLimit && history.isNotEmpty) break;
    final role = message.fromUser ? 'user' : 'assistant';
    if (history.isNotEmpty && history.first.role == role) {
      // Some models refuse two messages in a row from the same side.
      history.first = (
        role: role,
        content: '$text\n\n${history.first.content}',
      );
    } else {
      history.insert(0, (role: role, content: text));
    }
  }
  return [
    (role: 'system', content: about),
    if (history.isEmpty || history.first.role != 'user')
      (role: 'user', content: '[Scene: the story starts.]'),
    ...history,
  ];
}

/// What the character could have noticed lately, to look for lore in.
String recentText(List<Message> messages) => [
  for (final message in messages.skip(
    messages.length > 4 ? messages.length - 4 : 0,
  ))
    message.fromUser ? _userText(message.parts) : message.reply,
].join('\n');

/// Splits *actions* from speech in text a model wrote for the user.
List<MessagePart> partsFromText(String text) => [
  for (final (index, piece) in text.split('*').indexed)
    if (piece.trim().isNotEmpty)
      MessagePart(
        index.isOdd ? PartKind.action : PartKind.speech,
        piece.trim(),
      ),
];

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
