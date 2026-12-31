import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/common.dart';

/// Shows the numbers of one [chat], or of everything.
Future<void> openStats(BuildContext context, {int? chat}) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => StatsScreen(chat: chat)),
);

class StatsScreen extends StatefulWidget {
  const StatsScreen({this.chat, super.key});

  final int? chat;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  // Counting reads every message, so it's done once.
  late final StoryStore _store = AppScope.of(context).store;
  late final _all = _store.stats(chat: widget.chat);
  late final _people = widget.chat != null
      ? const <(CharacterInfo, int)>[]
      : ([
          for (final who in _store.characters())
            (who, _messages(_store.stats(character: who.id))),
        ]..sort((a, b) => b.$2.compareTo(a.$2)));

  static int _messages(StoryStats stats) => stats.mine + stats.replies;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final talked = [
      for (final (who, count) in _people)
        if (count > 0) (who, count),
    ];
    final numbers = [
      ('Messages', _number(_messages(_all))),
      ('Your words', _number(_all.myWords)),
      ('Their words', _number(_all.theirWords)),
      (
        'Words in a reply',
        _all.replies == 0 ? '0' : _number(_all.theirWords ~/ _all.replies),
      ),
      ('Longest reply', _number(_all.longest)),
      ('Other versions tried', _number(_all.versions - _all.replies)),
      ('Time spent writing', _time(_all.writing)),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Statistics')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final (name, value) in numbers)
                      Container(
                        width: 156,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              value,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(name),
                          ],
                        ),
                      ),
                  ],
                ),
                if (talked.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 28, 4, 8),
                    child: Text(
                      'Who you talk with',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  for (final (who, count) in talked)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: CharacterFace(card: app.card(who.id), size: 44),
                      title: Text(who.name),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: LinearProgressIndicator(
                          value: count / talked.first.$2,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      trailing: Text(
                        '${_number(count)} '
                        '${count == 1 ? 'message' : 'messages'}',
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 12345 as "12,345".
String _number(int number) =>
    '$number'.replaceAll(RegExp(r'(?<=\d)(?=(\d{3})+$)'), ',');

String _time(Duration time) => time.inHours > 0
    ? '${time.inHours} h ${time.inMinutes % 60} min'
    : time.inMinutes > 0
    ? '${time.inMinutes} min'
    : '${time.inSeconds} s';
