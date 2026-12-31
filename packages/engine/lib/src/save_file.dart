import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'age_lock.dart';
import 'attachment.dart';
import 'card.dart';
import 'chat_session.dart';
import 'facts.dart';
import 'moments.dart';
import 'story_store.dart';
import 'traits.dart';
import 'text_kinds.dart';

class SaveException implements Exception {
  const SaveException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// One point in a story, complete by itself.
///
/// Message ids count from 1, in order.
/// Without the conversation there are no messages, but the character still
/// knows what happened. See [SaveExport] for the files.
class SaveFile {
  const SaveFile({
    required this.name,
    required this.made,
    required this.messages,
    this.note = '',
    this.jobs = const [],
    this.moments = const [],
    this.card,
    this.characterName,
    this.sheet = const Profile(),
    this.files = const [],
  });

  final String name;
  final DateTime made;
  final String note;
  final List<Message> messages;
  final List<JobRecord> jobs;
  final List<Moment> moments;

  /// Who it's about, when the save came with its card.
  final CharacterCard? card;

  /// Who a conversation without a card is with.
  final String? characterName;

  /// What was worked out from the card, so it needn't be read again.
  final Profile sheet;

  /// The pictures and documents in [messages], when they came along.
  final List<NewFile> files;

  /// Made from everything in it but its name, so the same save has the same id
  /// everywhere, and no two different ones share it.
  String get id => fingerprint(jsonEncode(toJson()..remove('name')));

  static String fingerprint(String text) =>
      '${sha256.convert(utf8.encode(text))}';

  /// Which of the card's openings it started with.
  int get opening =>
      messages.isEmpty || messages.first.fromUser ? 0 : messages.first.active;

  /// What a character still knows of it in another scenario.
  List<Moment> get remembered => [
    for (final moment in moments)
      if (moment.origin != null) moment,
    for (final moment in momentsIn(messages, moments))
      if (moment.origin == null)
        Moment(id: 0, chatId: 0, text: moment.text, origin: name),
  ];

  factory SaveFile.fromJson(
    Map<String, Object?> json, {
    CharacterCard? card,
    Profile sheet = const Profile(),
    List<NewFile> files = const [],
  }) {
    final messages = [
      for (final (index, body) in _maps(json['messages']).indexed)
        Message.fromJson(body, id: index + 1),
    ];
    int? idOf(Object? at) =>
        at is int && at >= 1 && at <= messages.length ? at : null;
    return SaveFile(
      name: short('${json['name'] ?? ''}', 120),
      made: DateTime.parse(json['made']! as String),
      note: json['note'] as String? ?? '',
      messages: messages,
      jobs: [
        for (final job in _maps(json['jobs']))
          if (idOf(job['at']) case final id?)
            JobRecord(
              messageId: id,
              print: job['print']! as String,
              name: job['name']! as String,
              status: JobStatus.done,
              took: Duration.zero,
              changes: {
                for (final MapEntry(:key, :value)
                    in (job['changes']! as Map<String, Object?>).entries)
                  if (factNames.containsKey(key))
                    key: short(value! as String, 200),
              },
            ),
      ],
      moments: [
        for (final moment in _maps(json['moments']))
          if (short(moment['text']! as String, 1000) case final text
              when text.isNotEmpty)
            if (moment['at'] == null || idOf(moment['at']) != null)
              Moment(
                id: 0,
                chatId: 0,
                text: text,
                messageId: moment['at'] as int?,
                print: moment['print'] as String? ?? '',
                origin: moment['from'] as String?,
              ),
      ],
      card: card,
      sheet: sheet,
      files: files,
    );
  }

  static Iterable<Map<String, Object?>> _maps(Object? list) =>
      (list as List<Object?>? ?? const []).cast<Map<String, Object?>>();

  /// One line of at most [limit] letters.
  static String short(String text, int limit) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length > limit ? '${clean.substring(0, limit - 1)}…' : clean;
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'made': made.toUtc().toIso8601String(),
    if (note.isNotEmpty) 'note': note,
    'messages': [for (final message in messages) message.toJson()],
    'jobs': [
      for (final job in jobs)
        {
          'at': job.messageId,
          'print': job.print,
          'name': job.name,
          'changes': job.changes,
        },
    ],
    'moments': [for (final moment in moments) momentJson(moment)],
  };

  static Map<String, Object?> momentJson(Moment moment) => {
    'at': ?moment.messageId,
    if (moment.print.isNotEmpty) 'print': moment.print,
    'from': ?moment.origin,
    'text': moment.text,
  };

  /// Whether it holds something that can't happen with a locked [character].
  /// The card's own openings don't count, because the lock allows for them.
  bool breaksLockOf(CharacterCard character) {
    final openings = {...character.greetings.map(wordsOf)};
    return [
          note,
          for (final message in messages) ...[
            for (final part in message.parts) part.text,
            for (final version in message.versions)
              if (!openings.contains(wordsOf(version))) version,
          ],
          for (final job in jobs) ...job.changes.values,
          for (final moment in moments) moment.text,
          for (final file in files) file.text,
        ].any(breaksAgeLock) ||
        // Nobody can check what's on one.
        messages.any((message) => message.files.any((file) => file.isPicture));
  }

  /// Keeps only what's worth keeping of a chat's [jobs].
  static bool keeps(JobRecord job) =>
      job.status == JobStatus.done &&
      job.name != ChatSession.replyJob &&
      !job.name.startsWith(ChatSession.translationJob);
}
