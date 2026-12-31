import 'age_lock.dart';
import 'model_client.dart';

/// Saved instructions for how replies are written.
class Preset {
  const Preset({
    required this.name,
    this.id = '',
    this.instructions = '',
    this.last = '',
    this.replies,
  });

  factory Preset.fromJson(Map<String, Object?> json) => Preset(
    name: json['name'] as String? ?? '',
    id: json['id'] as String? ?? '',
    instructions: json['instructions'] as String? ?? '',
    last: json['last'] as String? ?? '',
    replies: switch (json['replies']) {
      final Map<String, Object?> replies => ReplySettings.fromJson(replies),
      _ => null,
    },
  );

  /// Reads one of ours, or a SillyTavern chat preset. Null for anything else.
  static Preset? read(Object? json, {required String name}) {
    if (json is! Map<String, Object?>) return null;
    if (json['format'] == format) return Preset.fromJson(json);
    final prompts = json['prompts'];
    if (prompts is! List) return null;
    final byId = {
      for (final prompt in prompts.whereType<Map<String, Object?>>())
        prompt['identifier']: prompt,
    };
    // The order for "any character" is the one people see and edit.
    final orders = switch (json['prompt_order']) {
      final List<Object?> list => list.whereType<Map<String, Object?>>(),
      _ => const <Map<String, Object?>>[],
    };
    final order = orders
        .where((order) => order['character_id'] == 100001)
        .followedBy(orders)
        .firstOrNull?['order'];
    final before = <String>[], after = <String>[];
    var past = false;
    for (final Object? step
        in order is List
            ? order
            : [
                for (final id in byId.keys) {'identifier': id, 'enabled': true},
              ]) {
      if (step is! Map || step['enabled'] != true) continue;
      if (step['identifier'] == 'chatHistory') past = true;
      final prompt = byId[step['identifier']];
      // Markers stand for things this app puts in by itself.
      if (prompt == null || prompt['marker'] == true) continue;
      if (prompt['content'] case final String text
          when text.trim().isNotEmpty) {
        (past ? after : before).add(text.trim());
      }
    }
    num? number(String name) => switch (json[name]) {
      final num value => value,
      _ => null,
    };
    // Their files always have every number, so what does nothing is left out.
    num? unless(String name, num nothing) =>
        number(name) == nothing ? null : number(name);
    return Preset(
      name: name,
      instructions: before.join('\n\n'),
      last: after.join('\n\n'),
      replies: ReplySettings(
        temperature: number('temperature')?.toDouble(),
        maxTokens: number('openai_max_tokens')?.toInt(),
        topP: unless('top_p', 1)?.toDouble(),
        topK: unless('top_k', 0)?.toInt(),
        minP: unless('min_p', 0)?.toDouble(),
        repeatPenalty: unless('repetition_penalty', 1)?.toDouble(),
      ),
    );
  }

  static const format = 'roleplay-engine-preset';

  final String name;
  final String id;

  /// How to write, told before the story.
  final String instructions;

  /// Told right before each reply, where models mind it the most.
  final String last;

  /// Its own reply settings, or null to use the app's.
  final ReplySettings? replies;

  Map<String, Object?> toJson() => {
    'format': format,
    'name': name,
    'id': id,
    'instructions': instructions,
    'last': last,
    'replies': replies?.toJson(),
  };
}

/// A preset's text, without the lines that ask for what the age lock stops.
String presetText(String text, {required bool locked}) => [
  for (final line in text.trim().split('\n'))
    if (!locked || !breaksAgeLock(line)) line,
].join('\n').trim();
