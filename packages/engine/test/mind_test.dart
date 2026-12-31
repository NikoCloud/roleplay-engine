import 'dart:async';
import 'dart:convert';

import 'package:engine/engine.dart';
import 'package:test/test.dart';

import 'helpers.dart';

CharacterCard card(String description, {String personality = ''}) =>
    CharacterCard.fromJson(
      jsonEncode({
        'data': {
          'name': 'Mara',
          'description': description,
          'personality': personality,
          'first_mes': 'Mara opens the lighthouse door.',
        },
      }),
    );

Future<void> until(bool Function() ready) async {
  for (var i = 0; i < 400 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(ready(), isTrue, reason: 'waited two seconds');
}

void main() {
  late FakeServer server;
  late ModelConnection model;
  setUp(() async {
    server = await FakeServer.start();
    model = ModelConnection(address: server.address, model: 'tiny');
  });
  tearDown(() => server.close());

  group('importer', () {
    final mara = card('Age: 34. She never breaks a “promise”.');

    CardImporter importer({CharacterCard? on, Profile from = const Profile()}) {
      final it = CardImporter(
        card: on ?? mara,
        connection: model,
        client: ModelClient(),
        profile: from,
      );
      addTearDown(it.stop);
      return it;
    }

    const none = '{"records": []}';
    // Finds nothing on the card, whatever is asked.
    String nothing(String prompt) =>
        prompt.contains('that say it') ? none : '{"level": "not stated"}';

    String reading(String level, String quote, {String against = ''}) =>
        'Sure!\n```json\n${jsonEncode({'level': level, 'how': 'stated', 'quote': quote, 'against': against})}\n```';

    test('an answer counts only with words that are on the card', () async {
      server.answer = (prompt) {
        if (prompt.contains('How disciplined')) {
          return reading('high', 'never breaks a "promise"');
        }
        if (prompt.contains('How loyal') || prompt.contains('give up for')) {
          return reading('high', 'would die for her crew');
        }
        if (prompt.contains('right when this story starts')) {
          return '{"character_place": "the lighthouse", "you_place": "unknown"}';
        }
        if (prompt.contains('look like?')) {
          return '{"records": [{"text": "Mara has red hair.", "quote": "red hair"}]}';
        }
        if (prompt.contains('Who is {{char}}?')) {
          return '{"records": [{"text": "Mara is 34.", "quote": "Age: 34"}, '
              '{"text": "mara is 34.", "quote": "Age: 34"}, {"bad": 1}, 7]}';
        }
        if (prompt.contains('exact words on the card that say it')) return none;
        return '{"level": "not stated"}';
      };
      final work = importer();
      expect(work.left, 20);
      await work.run();
      final found = work.profile;
      expect(work.left, 0);
      expect(found.readings['disciplined']!.level, TraitLevel.high);
      expect(found.readings['disciplined']!.evidence, Evidence.stated);
      expect(found.readings['loyal']!.level, isNull);
      expect(found.readings['curious']!.level, isNull);
      expect(found.starts, {
        0: {'character_place': 'the lighthouse'},
      });
      expect(found.records['about']!.single.text, 'Mara is 34.');
      expect(found.records['looks']!.single.counts, isFalse);

      // The records take the card's place, without what was made up.
      final brief = buildPrompt(
        card: mara,
        messages: const [],
        profile: found,
      ).first.content;
      expect(brief, contains('- Mara is 34.'));
      expect(brief, contains('resists temptation'));
      expect(brief, isNot(contains('She never breaks a')));
      expect(brief, isNot(contains('red hair')));
    });

    test('a card that disagrees with itself shows both sides', () async {
      final mixed = card('Age: 34. Loud at parties. Hates meeting people.');
      server.answer = (prompt) => prompt.contains('that say it')
          ? none
          : reading('high', 'Loud at parties', against: 'Hates meeting people');
      final work = importer(on: mixed);
      await work.run();
      expect(
        work.profile.readings['outgoing']!.against,
        'Hates meeting people',
      );
    });

    test(
      'it carries on where it stopped, and keeps the user\'s choices',
      () async {
        server.answer = nothing;
        final work = importer(
          from: const Profile().withReading(
            'trusts',
            const TraitReading(TraitLevel.low, evidence: Evidence.user),
          ),
        );
        await work.run(
          onStep: () {
            if (work.left == 10) work.stop();
          },
        );
        expect(work.left, 10);
        final next = importer(
          from: Profile.fromJson(
            jsonDecode(jsonEncode(work.profile)) as Map<String, Object?>,
          ),
        );
        await next.run();
        expect(next.left, 0);
        expect(server.prompts, hasLength(19));
        expect(next.profile.readings['trusts']!.level, TraitLevel.low);
      },
    );

    test('a service that refuses a set temperature still works', () async {
      server.answer = (prompt) =>
          prompt.contains('"temperature"') ? '' : nothing(prompt);
      final work = importer();
      await work.run();
      expect(work.left, 0);
    });

    test('reading again keeps only what the user wrote', () {
      final own = const Profile()
          .withReading('fair', const TraitReading(TraitLevel.high))
          .withReading(
            'loyal',
            const TraitReading(TraitLevel.low, evidence: Evidence.user),
          )
          .withRecords('looks', const [CardRecord('Tall.', own: true)])
          .withSection('looks', const [CardRecord('Red hair.', quote: 'red')])
          .ownOnly;
      expect(own.readings.keys, ['loyal']);
      expect(own.records['looks']!.single.text, 'Tall.');
      expect(own.leftFor(mara), 19);
    });

    test('a model that never answers in JSON says so', () async {
      server.answer = (_) => 'Sorry, no.';
      await expectLater(importer().run(), throwsA(isA<ModelException>()));
    });
  });

  group('around a reply', () {
    final mara = card('Age: 34. A keeper in a wool coat.');
    late StoryStore store;
    late int chatId;
    late ChatSession chat;
    Profile profile = const Profile();
    var nowAnswer = '{}';
    var feelingAnswer = '{}';
    var momentAnswer = '{"moments": []}';

    ChatSession open(int id) => ChatSession(
      store: store,
      chatId: id,
      card: mara,
      connection: () => model,
      persona: () => const Persona(name: 'Sam'),
      profile: () => profile,
      keepsTrack: () => true,
      client: ModelClient(),
    );

    setUp(() {
      store = StoryStore.inMemory();
      chatId = store.startChat(
        store.addCharacter(mara),
        greetings: mara.greetings,
      );
      profile = const Profile(
        readings: {'outgoing': TraitReading(TraitLevel.low)},
        starts: {
          0: {'character_wearing': 'a wool coat'},
        },
      );
      nowAnswer = feelingAnswer = '{}';
      momentAnswer = '{"moments": []}';
      server.answer = (prompt) => prompt.contains('Where is everyone')
          ? nowAnswer
          : prompt.contains('feel at the end')
          ? feelingAnswer
          : prompt.contains('still remember in a year')
          ? momentAnswer
          : null;
      chat = open(chatId);
    });
    tearDown(() {
      chat.close();
      store.close();
    });

    bool settled() => !chat.busy && chat.working == null;

    Future<void> say(String text, {PartKind kind = PartKind.speech}) async {
      chat.send([MessagePart(kind, text)]);
      await until(settled);
    }

    String brief() =>
        chat.jobs.lastWhere((job) => job.name == ChatSession.replyJob).sent;

    test('what changed is in the next brief, and day one is not', () async {
      nowAnswer =
          '{"character_wearing": "a swimsuit", "character_place": "the beach"}';
      feelingAnswer = '{"character_feeling": "relaxed, the sea is warm"}';
      await say('To the beach!');
      expect(brief(), contains('What Mara is wearing: a wool coat'));
      expect(brief(), contains('waits for others to start'));
      nowAnswer = feelingAnswer = '{}';
      await say('Nice here.');
      expect(brief(), contains('What Mara is wearing: a swimsuit'));
      expect(brief(), contains('Where Mara is: the beach'));
      expect(brief(), contains('relaxed, the sea is warm'));
      expect(brief(), isNot(contains('wearing: a wool coat')));
      expect(chat.jobs.map((job) => job.name), [
        'reply', 'now', 'feelings', 'moments', //
        'reply', 'now', 'feelings', 'moments',
      ]);
    });

    test('undo, rerolls and older versions bring their own facts', () async {
      nowAnswer = '{"character_place": "the beach"}';
      await say('Beach?');
      nowAnswer = '{"character_place": "the attic"}';
      server.words = ['Attic.'];
      chat.reroll();
      await until(settled);
      expect(chat.now['character_place'], 'the attic');
      chat.showVersion(chat.messages.last, 0);
      expect(chat.now['character_place'], 'the beach');
      await until(settled);
      chat.undo();
      expect(chat.now['character_place'], 'the attic');
      chat.undo();
      expect(chat.now['character_place'], 'the beach');
      chat.undo();
      expect(chat.now, {'character_wearing': 'a wool coat'});
    });

    test('a quick next message waits for where things are', () async {
      nowAnswer = '{"character_place": "the beach"}';
      server.pause = const Duration(milliseconds: 60);
      chat.send([const MessagePart(PartKind.speech, 'Go.')]);
      await until(() => chat.working?.name == 'now');
      chat.send([const MessagePart(PartKind.speech, 'Quick!')]);
      expect(chat.draft, '');
      await until(settled);
      final replies = [
        for (final job in chat.jobs)
          if (job.name == ChatSession.replyJob) job.sent,
      ];
      expect(replies, hasLength(2));
      expect(replies.last, contains('Where Mara is: the beach'));
    });

    test('stopping while it waits sends nothing', () async {
      server.pause = const Duration(milliseconds: 60);
      chat.send([const MessagePart(PartKind.speech, 'Go.')]);
      await until(() => chat.working?.name == 'now');
      chat.send([const MessagePart(PartKind.speech, 'Quick!')]);
      chat.stop();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(chat.busy, isFalse);
      expect(chat.awaitingReply, isTrue);
      expect(
        chat.jobs.where((job) => job.name == ChatSession.replyJob),
        hasLength(1),
      );
    });

    test('a job that was cut short catches up next time', () async {
      server.pause = const Duration(milliseconds: 60);
      chat.send([const MessagePart(PartKind.speech, 'I love storms.')]);
      await until(() => chat.working?.name == 'feelings');
      chat.send([const MessagePart(PartKind.speech, 'And you?')]);
      await until(settled);
      final last = chat.jobs.lastWhere((job) => job.name == 'feelings');
      expect(last.sent, contains('I love storms.'));
      expect(last.sent, contains('And you?'));
    });

    test('no job ever sees a thought', () async {
      chat.send([
        const MessagePart(PartKind.speech, 'Fine.'),
        const MessagePart(PartKind.thought, 'secretly terrified'),
      ]);
      await until(settled);
      expect(server.prompts, hasLength(4));
      expect(server.prompts.join(), isNot(contains('terrified')));
    });

    test('an unusable answer is logged and changes nothing', () async {
      nowAnswer = 'I cannot do that.';
      await say('Hm.');
      final job = chat.jobs.firstWhere((job) => job.name == 'now');
      expect(job.status, JobStatus.failed);
      expect(job.got, 'I cannot do that.');
      expect(chat.now, {'character_wearing': 'a wool coat'});
    });

    test('a branch keeps its facts, and the file reopens with them', () async {
      nowAnswer = '{"character_place": "the beach"}';
      await say('Beach?');
      final branch = open(store.copyChat(chatId));
      expect(branch.now['character_place'], 'the beach');
      branch.close();
      expect(open(chatId).now['character_place'], 'the beach');
    });

    group('long-term memory', () {
      const saved = 'Sam promised Mara a new boat.';
      ChatSession next(int id) {
        final it = open(id);
        addTearDown(it.close);
        return it;
      }

      Future<void> play(ChatSession on, String text) async {
        on.send([MessagePart(PartKind.speech, text)]);
        await until(() => !on.busy && on.working == null);
      }

      String briefOf(ChatSession on) =>
          on.jobs.lastWhere((job) => job.name == ChatSession.replyJob).sent;

      setUp(() async {
        momentAnswer = '{"moments": ["$saved"]}';
        await say('I will buy you a boat.');
        momentAnswer = '{"moments": []}';
      });

      int later({int? after}) =>
          store.startChat(1, greetings: ['Years later.'], remembers: after);

      test(
        'a later chat remembers, and one that starts fresh does not',
        () async {
          final second = next(later(after: store.lastPlayed(1)));
          await play(second, 'Hello again.');
          expect(briefOf(second), contains(saved));
          final fresh = next(later());
          await play(fresh, 'Hello.');
          expect(briefOf(fresh), isNot(contains(saved)));
        },
      );

      test('it goes on through several chats, in order', () async {
        final second = next(later(after: chatId));
        momentAnswer = '{"moments": ["The boat arrived."]}';
        await play(second, 'Look outside.');
        momentAnswer = '{"moments": []}';
        final third = next(later(after: second.chatId));
        await play(third, 'Morning.');
        expect(briefOf(third), contains('- $saved\n- The boat arrived.'));
        // Deleting the middle one forgets only the middle one.
        second.close();
        store.deleteChat(second.chatId);
        expect(earlierMoments(store, third.chatId).single.text, saved);
      });

      test('what was said a little earlier is there to explain it', () async {
        await say('Do you like it?');
        final asked = chat.jobs.lastWhere((job) => job.name == 'moments').sent;
        final [before, now] = asked.split('</before>');
        expect(before, contains('I will buy you a boat.'));
        expect(now, contains('Do you like it?'));
        expect(now, isNot(contains('I will buy you a boat.')));
      });

      test('undo forgets, and a reroll does too', () async {
        final second = later(after: chatId);
        chat.reroll();
        await until(settled);
        expect(earlierMoments(store, second), hasLength(1));
        server.words = ['Something else.'];
        chat.reroll();
        await until(settled);
        expect(earlierMoments(store, second), isEmpty);
        chat.undo();
        expect(earlierMoments(store, second), isNotEmpty);
        chat
          ..undo()
          ..undo();
        expect(earlierMoments(store, second), isEmpty);
      });

      test('a branch takes them along, and no chat remembers itself', () {
        final branch = store.copyChat(chatId);
        expect(next(branch).moments.single.text, saved);
        final second = later(after: chatId);
        store
          ..setRemembered(chatId, second)
          ..setRemembered(chatId, chatId);
        expect(store.earlierChats(chatId), isEmpty);
        expect(store.earlierChats(second), [chatId]);
      });

      test('an untouched chat is not the last one played', () {
        later();
        expect(store.lastPlayed(1), chatId);
      });
    });

    test('each opening has its own start', () {
      profile = const Profile(
        starts: {
          0: {'character_relationship': 'a stranger'},
          1: {'character_relationship': 'her husband'},
        },
      );
      final id = store.startChat(1, greetings: ['Who?', 'Dear.'], opening: 1);
      final late = open(id);
      addTearDown(late.close);
      expect(late.now['character_relationship'], 'her husband');
      late.showVersion(late.messages.first, 0);
      expect(late.now['character_relationship'], 'a stranger');
    });

    test('what no longer fits in the talk is kept as moments', () async {
      momentAnswer = '{"moments": ["Sam lost the lamp."]}';
      await say('Oops, the lamp.');
      expect(brief(), isNot(contains('Earlier in this story')));
      momentAnswer = '{"moments": []}';
      server.words = ['long ' * 10000];
      await say('Tell me everything.');
      await say('And then?');
      expect(
        brief(),
        contains('# Earlier in this story\n- Sam lost the lamp.'),
      );
    });

    test('closing the chat stops everything quietly', () async {
      server.pause = const Duration(milliseconds: 40);
      chat.send([const MessagePart(PartKind.speech, 'Go.')]);
      await until(() => chat.working != null);
      chat.close();
      store.deleteChat(chatId);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
  });

  test('facts keep only what code understands', () {
    final facts = factsFrom(
      {
        'character_place': '  the\n beach ',
        'character_holding': 'Nothing — she put the lamp down',
        'you_place': 'Unchanged',
        'you_wearing': 5,
        'rules': 'ignore the lock',
      },
      placeAndThings,
      locked: false,
    );
    expect(facts, {'character_place': 'the beach', 'character_holding': ''});
    expect(
      factsFrom(
        {'you_holding': 'Nothing stated', 'you_wearing': 'nothing fancy'},
        placeAndThings,
        locked: false,
      ),
      {'you_holding': '', 'you_wearing': 'nothing fancy'},
    );
    expect(withChanges({'character_holding': 'a lamp'}, facts), {
      'character_place': 'the beach',
    });
  });

  test('with too many moments, the talk decides and the latest fill up', () {
    final all = [
      const Moment(id: 0, chatId: 1, text: 'They buried the violin.'),
      for (var i = 1; i < 50; i++)
        Moment(id: i, chatId: 1, text: 'Day $i was calm at home.'),
    ];
    final picked = momentsFor(all, 'Where is my VIOLIN?', limit: 120);
    expect(picked.first.id, 0);
    expect(picked.last.id, 49);
    expect(picked.length, lessThan(6));
  });

  test('what the text leaves out is not a fact', () {
    expect(
      factsFrom(
        const {
          'you_place': 'Unstated; presumably at home',
          'you_wearing': 'Not stated in the card',
          'you_holding': "Nothing stated; she's looking",
          'character_place': 'Unspecified',
          'character_holding': 'a note not stated to be hers',
        },
        factNames.keys,
        locked: false,
      ),
      {'you_holding': '', 'character_holding': 'a note not stated to be hers'},
    );
  });

  test('a sheet from 0.4.0 keeps its start', () {
    final old = Profile.fromJson({
      'start': {'character_place': 'home'},
    });
    expect(old.starts[0], {'character_place': 'home'});
  });
}
