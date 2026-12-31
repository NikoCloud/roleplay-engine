import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../look.dart';
import '../widgets/common.dart';

Future<void> openMemory(BuildContext context, int chatId, int characterId) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MemoryScreen(chatId: chatId, characterId: characterId),
      ),
    );

/// What the character remembers in one chat, from it and from a save.
class MemoryScreen extends StatelessWidget {
  const MemoryScreen({
    required this.chatId,
    required this.characterId,
    super.key,
  });

  final int chatId;
  final int characterId;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final card = app.card(characterId);
    final all = app.store.moments(chatId);
    final here = [
      for (final moment in momentsIn(app.store.messages(chatId), all))
        if (moment.origin == null) moment,
    ];
    final brought = <String, List<Moment>>{};
    for (final moment in all) {
      if (moment.origin case final origin?) {
        (brought[origin] ??= []).add(moment);
      }
    }
    return Theme(
      data: chatTheme(app.colorsOf(characterId)),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text('What ${card.name} remembers')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    ..._part(context, app, 'This chat', here),
                    for (final MapEntry(key: origin, value: moments)
                        in brought.entries)
                      ..._part(context, app, origin, moments, origin: origin),
                    if (brought.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 32, 20, 0),
                        child: Text(
                          'To bring memories from another story, load a save '
                          'and use it in another scenario.',
                          style: TextStyle(
                            height: 1.5,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _part(
    BuildContext context,
    AppModel app,
    String title,
    List<Moment> moments, {
    String? origin,
  }) {
    /// Changes a moment, adds one, or removes it when left empty.
    Future<void> edit(Moment? old) async {
      final text = await askForText(
        context,
        title: 'Remember this',
        value: old?.text ?? '',
        hint: old == null
            ? 'For example: Sam promised Mara a new boat.'
            : 'Empty makes them forget it',
        lines: 3,
      );
      if (text == null || text == old?.text) return;
      app.changeMoment(chatId, old, text, origin: origin);
    }

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Add something to $title',
              icon: const Icon(Icons.add),
              onPressed: () => edit(null),
            ),
          ],
        ),
      ),
      if (moments.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Nothing worth remembering yet',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      for (final moment in moments)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(moment.text),
          onTap: () => edit(moment),
        ),
    ];
  }
}
