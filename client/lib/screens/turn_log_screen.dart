import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../look.dart';
import 'personality_screen.dart';

/// What the engine did around each reply, newest first.
class TurnLogScreen extends StatelessWidget {
  const TurnLogScreen({required this.chat, required this.theme, super.key});

  final ChatSession chat;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final shown = {for (final message in chat.messages) message.id: message};
    final jobs = [
      for (final job in chat.jobs.reversed)
        if (!job.name.startsWith(ChatSession.translationJob)) job,
    ];
    final remembered = chat.store.moments(chat.chatId);
    return Theme(
      data: theme,
      child: Scaffold(
        appBar: AppBar(title: const Text('Behind each reply')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: jobs.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'Once they reply, this shows what the model was '
                          'given and what changed in the story.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: jobs.length,
                      itemBuilder: (context, index) => _Job(
                        jobs[index],
                        card: chat.card,
                        remembered: remembered
                            .where(
                              (moment) =>
                                  moment.messageId == jobs[index].messageId &&
                                  moment.print == jobs[index].print,
                            )
                            .toList(),
                        // A heading wherever the next reply begins.
                        about:
                            index == 0 ||
                                jobs[index - 1].messageId !=
                                    jobs[index].messageId
                            ? shown[jobs[index].messageId]?.plainText ??
                                  'A reply that was removed'
                            : null,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Job extends StatelessWidget {
  const _Job(
    this.job, {
    required this.card,
    required this.remembered,
    this.about,
  });

  final JobRecord job;
  final CharacterCard card;
  final List<Moment> remembered;
  final String? about;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final writing = job.name == ChatSession.replyJob;
    final remembers = storyJobs.any(
      (known) => known.name == job.name && known.remembers,
    );
    final title = writing
        ? 'Reply'
        : storyJobs
                  .where((known) => known.name == job.name)
                  .firstOrNull
                  ?.title ??
              job.name;
    final seconds = (job.took.inMilliseconds / 1000).toStringAsFixed(1);
    final result = switch (job.status) {
      JobStatus.failed => writing ? 'cut off' : "didn't work, nothing changed",
      JobStatus.stopped => 'stopped, done next time',
      JobStatus.done when writing => job.got.toLowerCase(),
      JobStatus.done when remembers =>
        remembered.isEmpty ? 'nothing new' : '${remembered.length} new',
      JobStatus.done when job.changes.isEmpty => 'nothing changed',
      JobStatus.done => '${job.changes.length} changed',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (about case final about?)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 4),
            child: Text(
              about.replaceAll('*', '').replaceAll('\n', ' '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: storyFont, fontSize: 16),
            ),
          ),
        ExpansionTile(
          key: ValueKey(job),
          tilePadding: const EdgeInsets.symmetric(horizontal: 20),
          childrenPadding: const EdgeInsets.only(bottom: 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(title),
          subtitle: Text(
            '$seconds s, $result',
            style: TextStyle(
              color: job.status == JobStatus.failed
                  ? colors.error
                  : colors.onSurfaceVariant,
            ),
          ),
          children: [
            FactList(job.changes, card: card),
            if (remembers)
              for (final moment in remembered)
                ListTile(title: Text(moment.text)),
            if (job.sent.isNotEmpty)
              _Words(writing ? 'The brief' : 'What it was asked', job.sent),
            if (job.got.isNotEmpty && !writing)
              _Words('What it answered', job.got),
          ],
        ),
      ],
    );
  }
}

class _Words extends StatelessWidget {
  const _Words(this.title, this.text);

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        SelectableText(
          text,
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}
