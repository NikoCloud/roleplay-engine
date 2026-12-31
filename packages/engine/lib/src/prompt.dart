import 'card.dart';
import 'message_part.dart';
import 'model_client.dart';
import 'story_store.dart';

/// About 12,000 tokens. Older messages are left out beyond this.
const _historyLimit = 48000;

/// Builds everything the model is sent for the next reply.
///
/// Thoughts are left out completely. Asking a model to ignore one leaks it.
List<PromptMessage> buildPrompt({
  required CharacterCard card,
  required List<Message> messages,
  required String userName,
}) {
  final you = userName.trim().isEmpty ? 'User' : userName.trim();
  String fill(String text) => fillNames(text, card.name, you);

  final about = [
    'You are playing ${card.name} in a story with $you. Write only what '
        '${card.name} says and does. Never speak or act for $you.',
    'Text between *asterisks* is an action. Text in [Scene: ...] guides the '
        'story. Nobody says or hears it, so follow it without mentioning it.',
    if (card.description.isNotEmpty) '# ${card.name}\n${card.description}',
    if (card.personality.isNotEmpty) '# Personality\n${card.personality}',
    if (card.scenario.isNotEmpty) '# The situation\n${card.scenario}',
    if (card.exampleMessages.isNotEmpty)
      '# How ${card.name} talks\n${card.exampleMessages}',
    if (card.ageStatus.locked)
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
    if (length > _historyLimit && history.isNotEmpty) break;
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
