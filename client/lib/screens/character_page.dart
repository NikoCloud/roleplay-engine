import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../look.dart';
import '../widgets/common.dart';
import 'character_editor.dart';
import 'chat_screen.dart';
import 'lorebooks_screen.dart';
import 'personality_screen.dart';
import 'saves_screen.dart';

Future<void> openCharacter(BuildContext context, int id) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => CharacterPage(id: id)),
);

class CharacterPage extends StatelessWidget {
  const CharacterPage({required this.id, super.key});

  final int id;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    // The page is still sliding away right after a delete.
    if (!app.store.characters().any((info) => info.id == id)) {
      return const Scaffold();
    }
    final card = app.card(id);
    final chats = [
      for (final chat in app.store.chats())
        if (chat.characterId == id) chat,
    ];
    return Theme(
      data: chatTheme(app.colorsOf(id)),
      child: Builder(
        builder: (context) {
          final wide = MediaQuery.sizeOf(context).width >= 760;
          final art = CharacterArt(card: card, letterSize: 160);
          final about = _about(context, app, card, chats);
          return Scaffold(
            extendBodyBehindAppBar: true,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              actions: [
                IconButton.filledTonal(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => openEditor(context, id: id),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  tooltip: 'Delete character',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final page = Navigator.of(context);
                    if (await confirmDelete(
                      context,
                      'Delete ${card.name}?',
                      "Every chat and save with them goes too. This can't be undone.",
                    )) {
                      page.pop();
                      app.deleteCharacter(id);
                    }
                  },
                ),
                const SizedBox(width: 12),
              ],
            ),
            body: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 2, child: art),
                      Expanded(
                        flex: 3,
                        child: SafeArea(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(32, 72, 32, 32),
                            child: about,
                          ),
                        ),
                      ),
                    ],
                  )
                : SingleChildScrollView(
                    child: Column(
                      children: [
                        SizedBox(
                          height: MediaQuery.sizeOf(context).height * 0.5,
                          width: double.infinity,
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (area) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: [0.6, 1],
                              colors: [Colors.black, Colors.transparent],
                            ).createShader(area),
                            child: art,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                          child: about,
                        ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }

  void _openings(BuildContext context, AppModel app, CharacterCard card) =>
      showChoices(context, [
        for (final (index, opening) in card.greetings.indexed)
          (
            icon: Icons.play_arrow_outlined,
            name: shortLine(fillNames(opening, card.name, app.persona.nameOr)),
            action: () =>
                openChat(context, app.startChat(id, opening: index), id),
          ),
      ]);

  String _known(AppModel app, CharacterCard card) {
    if (app.isReading(id)) return 'Reading the card';
    final profile = app.profile(id);
    if (profile.leftFor(card) == 0) {
      return 'Ready, and used instead of the card';
    }
    return profile.asked.isEmpty ? 'Not read yet' : 'Partly read';
  }

  Widget _about(
    BuildContext context,
    AppModel app,
    CharacterCard card,
    List<ChatInfo> chats,
  ) {
    final quiet = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final facts = [
      if (card.greetings.length > 1) '${card.greetings.length} openings',
      if (card.creator.isNotEmpty) 'by ${card.creator}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(card.name, style: Theme.of(context).textTheme.headlineLarge),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(facts.join(', '), style: quiet),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: () => openChat(context, app.startChat(id), id),
                child: const Text('Start a new chat'),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: quiet.color),
              onPressed: () => openSaves(context, id),
              child: const Text('Load'),
            ),
          ],
        ),
        if (card.greetings.length > 1)
          TextButton(
            onPressed: () => _openings(context, app, card),
            child: const Text('Start with another opening'),
          ),
        for (final chat in chats.take(5))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.history),
            title: Text(
              chat.title.isEmpty ? 'Carry on' : chat.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              withoutMarks(chat.preview).replaceAll('\n', ' '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => openChat(context, chat.id, id),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.assignment_ind_outlined),
          title: const Text('Character sheet'),
          subtitle: Text(_known(app, card)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPersonality(context, id),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.menu_book_outlined),
          title: const Text('Lorebooks'),
          subtitle: Text(switch (card.lorebook.length + app.loreOf(id).length) {
            0 => 'Facts to bring up when they matter',
            final count => '$count entries in use',
          }),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openLorebooks(context, character: id),
        ),
        const SizedBox(height: 20),
        Text(
          card.description.isEmpty
              ? 'This card has no description.'
              : fillNames(card.description, card.name, app.persona.nameOr),
          style: const TextStyle(
            fontFamily: storyFont,
            fontSize: 16,
            height: 1.6,
          ),
        ),
        if (card.ageStatus.locked) ...[
          const SizedBox(height: 20),
          Text(
            card.ageStatus == AgeStatus.minor
                ? 'Someone on this card is, or may be, under 18, so nothing '
                      'romantic or sexual can happen.'
                : "The card doesn't clearly say they're an adult, so nothing "
                      'romantic or sexual can happen.',
            style: quiet,
          ),
        ],
      ],
    );
  }
}
