import 'prompt.dart';
import 'story_store.dart';

/// Something a character still knows long after it happened.
class Moment {
  const Moment({
    required this.id,
    required this.chatId,
    required this.text,
    this.messageId,
    this.print = '',
  });

  final int id;
  final int chatId;
  final String text;

  /// The reply it comes from, or null when the user wrote it.
  final int? messageId;

  /// Which wording of that reply it's about.
  final String print;
}

/// Stands for the exact wording of the reply at [at], and of what the user
/// said just before it.
String printOf(List<Message> messages, int at) {
  var from = at;
  while (from > 0 && messages[from - 1].fromUser) {
    from--;
  }
  var hash = 0x811c9dc5;
  for (final message in messages.sublist(from, at + 1)) {
    for (final unit in '${noticedText(message)}\n'.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
  }
  return hash.toRadixString(16);
}

/// The moments that are still part of the story in [messages], oldest first.
///
/// Those from replies that were undone, edited or rerolled don't count, and
/// count again if the reply comes back.
List<Moment> momentsIn(List<Message> messages, List<Moment> all) {
  if (all.isEmpty) return const [];
  final prints = <int, String>{};
  final wanted = {for (final moment in all) ?moment.messageId};
  for (var at = 0; at < messages.length; at++) {
    if (wanted.contains(messages[at].id)) {
      prints[messages[at].id] = printOf(messages, at);
    }
  }
  return [
    for (final moment in all)
      if (moment.messageId == null || prints[moment.messageId] == moment.print)
        moment,
  ];
}

/// What was remembered in the chats before [chatId], oldest first.
List<Moment> earlierMoments(StoryStore store, int chatId) => [
  for (final earlier in store.earlierChats(chatId).reversed)
    if (store.moments(earlier) case final moments when moments.isNotEmpty)
      ...momentsIn(store.messages(earlier), moments),
];

/// The ones worth sending when there are too many: what the talk is about
/// comes first, and then what happened last. They stay in order.
List<Moment> momentsFor(List<Moment> all, String recent, {int limit = 3000}) {
  if (all.fold(0, (sum, moment) => sum + moment.text.length) <= limit) {
    return all;
  }
  final heard = _words(recent);
  final ranked = [
    for (final (index, moment) in all.indexed)
      (index: index, hits: _words(moment.text).intersection(heard).length),
  ]..sort((a, b) => a.hits != b.hits ? b.hits - a.hits : b.index - a.index);
  final kept = <int>{};
  var length = 0;
  for (final (:index, hits: _) in ranked) {
    length += all[index].text.length;
    if (length > limit) break;
    kept.add(index);
  }
  return [
    for (final (index, moment) in all.indexed)
      if (kept.contains(index)) moment,
  ];
}

/// The words that say what a text is about, which are mostly the long ones.
Set<String> _words(String text) => {
  for (final match in RegExp(
    r'\p{L}{4,}',
    unicode: true,
  ).allMatches(text.toLowerCase()))
    if (!_common.contains(match[0])) match[0]!,
};

const _common = {
  'that', 'this', 'with', 'from', 'have', 'they', 'them', 'their', 'then', //
  'than', 'there', 'were', 'what', 'when', 'where', 'which', 'will', 'would',
  'could', 'should', 'about', 'after', 'before', 'into', 'just', 'like',
  'your', 'been', 'back', 'only', 'over', 'some', 'told', 'said',
};
