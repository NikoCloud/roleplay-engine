import 'dart:convert';

import 'package:engine/engine.dart';
import 'package:test/test.dart';

import 'helpers.dart';

CharacterCard card(List<String> openings) => CharacterCard.fromJson(
  jsonEncode({
    'data': {
      'name': 'Mara',
      'description': 'Age: 34.',
      'first_mes': openings.first,
      'alternate_greetings': openings.skip(1).toList(),
    },
  }),
);

const novel =
    'Rain hits the glass. Mara looks up.\n\n"You came," she says. '
    'I hoped so, she thinks.';

void main() {
  test('all four kinds are read back as they were written', () {
    const runs = [
      (PartKind.direction, 'It rains.'),
      (PartKind.action, 'She waves.'),
      (PartKind.speech, '"Hi."'),
      (PartKind.thought, 'At last.'),
    ];
    final text = fromKinds(runs);
    expect(text, '[Scene: It rains.] *She waves.* "Hi." ((At last.))');
    expect([
      for (final (kind, piece) in kindsIn(text))
        if (piece.trim().isNotEmpty) (kind, piece.trim()),
    ], runs);
  });

  test('a story like a novel shows what is said apart from the rest', () {
    expect(kindsIn('She nods. "Hi," she says.'), const [
      (PartKind.action, 'She nods. '),
      (PartKind.speech, '"Hi,"'),
      (PartKind.action, ' she says.'),
    ]);
    expect(kindsIn('Just talking.'), const [
      (PartKind.speech, 'Just talking.'),
    ]);
  });

  test('clear marks are enough, and doubtful ones are left alone', () {
    expect(sortedByMarks('*She waves.* Hello!'), '*She waves.* "Hello!"');
    expect(
      sortedByMarks('She waves. “Hello!” She grins.'),
      '*She waves.* “Hello!” *She grins.*',
    );
    expect(sortedByMarks('She waves.'), null);
    expect(sortedByMarks('[Day 1] She waves.'), null);
    expect(sortedByMarks('*She waves.* "Hi." It rains.'), null);
    expect(sortedByMarks('<div>*Hi* "you"</div>'), null);
    expect(sortedByMarks('![a](http://b.c) *Hi*'), null);
  });

  test('a stressed word stays in its sentence', () {
    List<String> cut(String text) => [
      for (final piece in piecesOf(text)!) piece.text.trim(),
    ];
    expect(cut('A loud *crash* right here. "I *really* do."'), [
      'A loud crash right here.',
      '"I really do."',
    ]);
    expect(cut('"Stop!" *she grabs him* "Now!"'), [
      '"Stop!"',
      'she grabs him',
      '"Now!"',
    ]);
    expect(cut("You're late, she says."), ["You're late,", 'she says.']);
  });

  test('no word is ever lost, whatever the marks', () {
    for (final text in [
      '**Bold** and *it (is) "odd" * here [a [b] c] ((x) y)) z',
      '* one\n* two\n***\n"never closed\n_so_ snake_case',
      '{{user}} threw {{roll:d6}}. "5\'11" tall," he said...',
      '((open *star "quote [brack',
      'Ünï "ça" *là* 你好。你好！',
      '[Scene: Night] *She waits.*',
    ]) {
      final pieces = piecesOf(text)!;
      for (final kind in PartKind.values) {
        final sorted = fromPieces(pieces, [for (final _ in pieces) kind]);
        expect(wordsOf(sorted), wordsOf(text));
      }
    }
  });

  group('importer', () {
    late FakeServer server;
    late CardImporter importer;
    setUp(() async => server = await FakeServer.start());
    tearDown(() => server.close());

    Future<Profile> sort(CharacterCard card) async {
      importer = CardImporter(
        card: card,
        connection: ModelConnection(address: server.address, model: 'tiny'),
        client: ModelClient(),
      );
      await importer.run(onlyOpenings: true);
      return importer.profile;
    }

    test('the model picks the kinds, and the card stays as it is', () async {
      server.answer = (_) =>
          '{"1":"direction","2":"action","3":"speech","4":"action",'
          '"5":"thought"}';
      final mara = card([novel]);
      final profile = await sort(mara);
      expect(
        profile.greetingsOf(mara).single,
        '[Scene: Rain hits the glass.] *Mara looks up.*\n\n'
        '"You came," *she says.* ((I hoped so, she thinks.))',
      );
      expect(mara.greetings.single, novel);
      final loaded = Profile.fromJson(
        jsonDecode(jsonEncode(profile.toJson())) as Map<String, Object?>,
      );
      expect(loaded.greetingsOf(mara), profile.greetingsOf(mara));
    });

    test('an opening someone waits for goes first', () async {
      server.answer = (_) => '{"1":"action"}';
      final mara = card(['She waves.', 'She runs.', 'She hides.']);
      final importer = CardImporter(
        card: mara,
        connection: ModelConnection(address: server.address, model: 'tiny'),
        client: ModelClient(),
      )..want(2);
      await importer.run(
        onlyOpenings: true,
        onStep: () {
          if (importer.profile.openings.length == 1) importer.want(1);
        },
      );
      expect(importer.profile.openings.keys, [2, 1, 0]);

      final one = CardImporter(
        card: mara,
        connection: ModelConnection(address: server.address, model: 'tiny'),
        client: ModelClient(),
      )..want(1);
      await one.run(onlyWanted: true);
      expect(one.profile.openings.keys, [1]);
    });

    test('a useless answer leaves it to the marks', () async {
      server.answer = (_) => 'No idea.';
      final mara = card(['She waves. "Hi."']);
      expect((await sort(mara)).greetingsOf(mara), ['*She waves.* "Hi."']);
    });

    test('a sorted opening follows its text, and only that', () async {
      server.answer = (_) => '{"1":"action"}';
      final before = card(['She waves.', 'She runs.']);
      final after = card(['She runs.', 'She hides.']);
      final profile = (await sort(
        before,
      )).withOpenings(before.greetings, after.greetings);
      expect(profile.greetingsOf(after), ['*She runs.*', 'She hides.']);
      final wrong = const Profile().withOpening(
        0,
        const SortedOpening('*Something else.*'),
      );
      expect(wrong.greetingsOf(before).first, 'She waves.');
    });
  });

  test('dice in an opening keep how they fell', () {
    final store = StoryStore.inMemory();
    addTearDown(store.close);
    final mara = card(['She rolls {{roll:1d999999}}. "Ha!"']);
    final id = store.addCharacter(mara);
    final chat = store.startChat(id, greetings: mara.greetings);
    String now() => store.messages(chat).single.reply;
    const sorted = '*She rolls {{roll:1d999999}}.* "Ha!"';
    store.sortOpenings(id, [sorted]);
    final first = now();
    expect(first, matches(RegExp(r'^\*She rolls \d+\.\* "Ha!"$')));
    store.sortOpenings(id, [sorted]);
    expect(now(), first);
    expect(madeFrom('{{random:a,b}}', 'Anything', plainly: true), isFalse);
  });

  test('sorted openings reach chats where nothing was said yet', () {
    final store = StoryStore.inMemory();
    addTearDown(store.close);
    final mara = card(['She waves.', 'She runs.']);
    final id = store.addCharacter(mara);
    final fresh = store.startChat(id, greetings: mara.greetings);
    final going = store.startChat(id, greetings: mara.greetings);
    store
      ..addMessage(
        going,
        store.nextTurn(going),
        Message.user(const [MessagePart(PartKind.speech, 'Hi')]),
      )
      ..sortOpenings(id, ['*She waves.*', '*She runs.*']);
    expect(store.messages(fresh).single.versions, [
      '*She waves.*',
      '*She runs.*',
    ]);
    expect(store.messages(going).first.reply, 'She waves.');
  });
}
