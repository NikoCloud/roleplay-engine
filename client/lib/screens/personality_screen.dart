import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../look.dart';
import '../widgets/common.dart';
import 'connect_screen.dart';
import 'opening_screen.dart';

Future<void> openPersonality(BuildContext context, int id) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => PersonalityScreen(id: id)),
);

/// The card as sorted records and traits, with the words behind each one.
class PersonalityScreen extends StatelessWidget {
  const PersonalityScreen({required this.id, super.key});

  final int id;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final card = app.card(id);
    final profile = app.profile(id);
    return Theme(
      data: chatTheme(app.colorsOf(id)),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Character sheet')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    _reader(context, app, card, profile),
                    for (final section in sheetSections)
                      ..._section(context, app, card, profile, section),
                    if (card.greetings.isNotEmpty) ...[
                      const _Heading('Openings'),
                      for (final (index, text)
                          in profile.greetingsOf(card).indexed)
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          title: Text(
                            shortLine(
                              fillNames(text, card.name, app.persona.nameOr),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(switch (profile.openings[index]) {
                            null => 'As the card has it',
                            SortedOpening(own: true) => 'Sorted by you',
                            _ => 'Sorted into speech, actions and more',
                          }),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => openOpening(context, id, index),
                        ),
                    ],
                    const _Heading('Personality'),
                    for (final trait in traitsFor(card))
                      _trait(context, app, trait, profile.readings[trait.id]),
                    for (final MapEntry(key: opening, value: facts)
                        in profile.starts.entries)
                      if (facts.isNotEmpty) ...[
                        _Heading(
                          card.greetings.length > 1
                              ? 'How opening ${opening + 1} starts'
                              : 'When the story starts',
                        ),
                        FactList(facts, card: card),
                      ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _reader(
    BuildContext context,
    AppModel app,
    CharacterCard card,
    Profile profile,
  ) {
    final total = Profile.questionsFor(card);
    final left = profile.leftFor(card);
    final problem = app.readingProblem(id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (app.isReading(id)) ...[
            LinearProgressIndicator(value: (total - left) / total),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Reading the card, ${total - left} of $total. You can '
                    'start playing meanwhile.',
                  ),
                ),
                TextButton(
                  onPressed: () => app.stopReading(id),
                  child: const Text('Stop'),
                ),
              ],
            ),
          ] else ...[
            Text(
              left == 0
                  ? 'The model gets this sheet instead of the card. Tap '
                        'anything to change it. What you write always wins.'
                  : 'Your model can sort the card into this sheet, with the '
                        "card's own words behind each entry. Until it's done, "
                        'chats use the card as it is.',
            ),
            if (left > 0) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: app.connection == null
                    ? () => openConnect(context)
                    : () => app.readCharacter(id),
                child: Text(
                  app.connection == null
                      ? 'Connect a model'
                      : profile.asked.isEmpty
                      ? 'Read the card'
                      : 'Read the rest',
                ),
              ),
            ] else ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _again(context, app),
                child: const Text('Read the card again'),
              ),
            ],
          ],
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                problem,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _again(BuildContext context, AppModel app) async {
    if (!await confirmDelete(
      context,
      'Read the card again?',
      'Everything the model found is replaced. What you wrote or chose '
          'yourself stays.',
      action: 'Read again',
    )) {
      return;
    }
    app.changeProfile(id, (now) => now.ownOnly);
    await app.readCharacter(id);
  }

  /// Changes one record, adds one, or removes it when left empty.
  Future<void> _edit(
    BuildContext context,
    AppModel app,
    SheetSection section,
    CardRecord? old,
  ) async {
    final text = await askForText(
      context,
      title: section.title,
      value: old?.text ?? '',
      hint: old == null ? 'One short sentence' : 'Empty removes it',
      lines: 3,
    );
    if (text == null || (text == old?.text && old!.counts)) return;
    app.changeProfile(id, (now) {
      final list = [...?now.records[section.id]];
      final at = old == null ? -1 : list.indexOf(old);
      if (at >= 0) list.removeAt(at);
      if (text.isNotEmpty) {
        list.insert(at < 0 ? list.length : at, CardRecord(text, own: true));
      }
      return now.withRecords(section.id, list);
    });
  }

  List<Widget> _section(
    BuildContext context,
    AppModel app,
    CharacterCard card,
    Profile profile,
    SheetSection section,
  ) {
    final records = profile.records[section.id] ?? const [];
    final quiet = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      height: 1.4,
    );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                section.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Add to ${section.title}',
              icon: const Icon(Icons.add),
              onPressed: () => _edit(context, app, section, null),
            ),
          ],
        ),
      ),
      if (records.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            profile.asked.contains(section.id)
                ? "The card doesn't say."
                : 'Not read yet',
            style: quiet,
          ),
        ),
      for (final record in records)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(fillNames(record.text, card.name, app.persona.nameOr)),
          subtitle: Text(
            record.own
                ? 'Yours'
                : record.counts
                ? '“${record.quote}”'
                : "Left out, because its quote isn't on the card. Tap and "
                      'save to keep it.',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: quiet.copyWith(
              fontFamily: record.own || !record.counts ? null : storyFont,
            ),
          ),
          onTap: () => _edit(context, app, section, record),
        ),
    ];
  }

  Widget _trait(
    BuildContext context,
    AppModel app,
    Trait trait,
    TraitReading? reading,
  ) {
    final colors = Theme.of(context).colorScheme;
    final level = reading?.level;
    final quiet = TextStyle(color: colors.onSurfaceVariant, height: 1.4);
    void choose(TraitLevel? level) => app.changeProfile(
      id,
      (now) => now.withReading(
        trait.id,
        TraitReading(level, evidence: Evidence.user),
      ),
    );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      title: Row(
        children: [
          Expanded(child: Text(trait.name)),
          Text(
            level == null
                ? reading == null
                      ? ''
                      : 'Not stated'
                : _levelNames[level]!,
            style: TextStyle(
              color: level == null ? colors.onSurfaceVariant : colors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      subtitle: level == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trait.at(level), style: quiet),
                if (reading!.evidence == Evidence.user)
                  Text('Your choice', style: quiet)
                else
                  Text(
                    '${reading.evidence == Evidence.stated ? 'The card says' : 'Suggested by'}: '
                    '“${reading.quote}”',
                    style: quiet.copyWith(fontFamily: storyFont),
                  ),
                if (reading.against.isNotEmpty)
                  Text(
                    'But it also says: “${reading.against}”',
                    style: quiet.copyWith(
                      fontFamily: storyFont,
                      color: colors.error,
                    ),
                  ),
              ],
            ),
      onTap: () => showChoices(context, [
        for (final choice in TraitLevel.values)
          (
            icon: choice == level
                ? Icons.radio_button_checked
                : Icons.radio_button_off,
            name: '${_levelNames[choice]}: ${trait.at(choice)}',
            action: () => choose(choice),
          ),
        (
          icon: level == null && reading != null
              ? Icons.radio_button_checked
              : Icons.radio_button_off,
          name: 'Leave it open',
          action: () => choose(null),
        ),
      ]),
    );
  }
}

const _levelNames = {
  TraitLevel.low: 'Low',
  TraitLevel.medium: 'Medium',
  TraitLevel.high: 'High',
};

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

/// Facts in plain words, such as where everyone is.
class FactList extends StatelessWidget {
  const FactList(this.facts, {required this.card, super.key});

  final Facts facts;
  final CharacterCard card;

  @override
  Widget build(BuildContext context) {
    final you = AppScope.of(context).persona.name;
    return Column(
      children: [
        for (final MapEntry(:key, :value) in factNames.entries)
          if (facts[key] case final fact?)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: Text(
                you.isEmpty
                    ? fillNames(
                        value.replaceAll('{{user}} is', 'you are'),
                        card.name,
                        'you',
                      )
                    : fillNames(value, card.name, you),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              subtitle: Text(
                fact.isEmpty ? 'Nothing any more' : fact,
                style: TextStyle(
                  fontSize: 15,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
      ],
    );
  }
}
