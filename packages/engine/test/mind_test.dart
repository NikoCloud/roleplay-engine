import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:engine/engine.dart';
import 'package:sqlite3/sqlite3.dart';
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
      expect(work.left, 21);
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
        // The opening is asked about twice, because the answer had no kinds.
        expect(server.prompts, hasLength(21));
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
      expect(own.leftFor(mara), 20);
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

    test('the key is in no prompt, log, story file, export or error', () async {
      const key = 'test-key-93417';
      final folder = Directory.systemTemp.createTempSync('key_test');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = '${folder.path}/story.db';
      final kept = StoryStore.open(path);
      final id = kept.startChat(
        kept.addCharacter(mara),
        greetings: mara.greetings,
      );
      final talk = ChatSession(
        store: kept,
        chatId: id,
        card: mara,
        connection: () =>
            ModelConnection(address: model.address, model: 'tiny', key: key),
        persona: () => const Persona(name: 'Sam'),
        profile: () => profile,
        keepsTrack: () => true,
        client: ModelClient(),
      )..send(const [MessagePart(PartKind.speech, 'Hi.')]);
      await until(() => !talk.busy && talk.working == null);
      final out = SaveExport(kept.saveFile(kept.addSave(id)), user: 'Sam');
      final log = [
        for (final job in talk.jobs) '${job.sent} ${job.got}',
      ].join();
      server.answer = (_) => '';
      talk.send(const [MessagePart(PartKind.speech, 'Again.')]);
      await until(() => !talk.busy && talk.working == null);
      expect(talk.problem, isNotNull);
      expect(log, contains('Mara'));
      talk.close();
      kept.close();
      for (final place in [
        ...server.prompts,
        log,
        talk.problem!,
        out.conversation,
        out.layer,
        for (final file in folder.listSync().whereType<File>())
          latin1.decode(file.readAsBytesSync()),
      ]) {
        expect(place, isNot(contains(key)));
      }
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
      // The clock is too coarse to tell saves this close together apart.
      var minute = 0;
      int save(int id, {int? upTo}) => store.addSave(
        id,
        upTo: upTo,
        made: DateTime.utc(2026, 1, 1, 0, minute++),
      );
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

      /// Saves [from] and starts another scenario with it.
      ChatSession later(ChatSession from) => next(
        store.startChat(
          1,
          greetings: ['Years later.'],
          brought: store.saveFile(save(from.chatId)).remembered,
        ),
      );

      test('only a save is remembered in another scenario', () async {
        final second = later(chat);
        await play(second, 'Hello again.');
        expect(briefOf(second), contains(saved));
        final fresh = next(store.startChat(1, greetings: ['Hi.']));
        await play(fresh, 'Hello.');
        expect(briefOf(fresh), isNot(contains(saved)));
      });

      test('it goes on through several scenarios, in order', () async {
        final second = later(chat);
        momentAnswer = '{"moments": ["The boat arrived."]}';
        await play(second, 'Look outside.');
        momentAnswer = '{"moments": []}';
        final third = later(second);
        // They have their own copy, whatever happens to the rest.
        second.close();
        store.deleteChat(second.chatId);
        for (final save in store.saves(1)) {
          store.deleteSave(save.id);
        }
        await play(third, 'Morning.');
        expect(briefOf(third), contains('- $saved\n- The boat arrived.'));
        expect(third.moments, isEmpty);
      });

      test('a save never changes, and loading carries on from it', () async {
        nowAnswer = '{"character_place": "the beach"}';
        await say('Beach?');
        final id = save(chatId);
        nowAnswer = '{"character_place": "the attic"}';
        await say('Attic?');
        store.deleteChat(chatId);
        for (var time = 0; time < 2; time++) {
          final loaded = next(store.startFromSave(1, store.saveFile(id)));
          expect(loaded.messages, hasLength(5));
          expect(loaded.now['character_place'], 'the beach');
          expect(loaded.moments.single.text, saved);
          expect(loaded.canUndo, isFalse);
          loaded.reroll();
          await until(() => !loaded.busy && loaded.working == null);
        }
      });

      test('a save from an earlier message knows nothing later', () async {
        final early = chat.messages.last.id;
        momentAnswer = '{"moments": ["They broke up."]}';
        await say('Goodbye.');
        final kept = store.saveFile(save(chatId, upTo: early));
        expect(kept.remembered.single.text, saved);
        expect(kept.messages, hasLength(3));
        final now = store.saveFile(save(chatId));
        expect(now.remembered, hasLength(2));
      });

      /// Saves the chat and writes it out.
      SaveExport export() =>
          SaveExport(store.saveFile(save(chatId)), user: 'Sam');
      ({String name, Uint8List bytes}) file(String name, String text) =>
          (name: name, bytes: utf8.encode(text));

      test('two files, and the plain one keeps thoughts to itself', () async {
        store.changeCharacter(
          1,
          CharacterCard.fromJson(
            jsonEncode({
              'data': {
                'name': 'Mara',
                'description': 'Age: 34.',
                'avatar': 'data:image/png;base64,AAAA',
                'assets': [
                  {'type': 'icon', 'uri': 'data:image/png;base64,BBBB'},
                  {'type': 'icon', 'uri': 'ccdefault:'},
                ],
              },
            }),
            art: Uint8List.fromList([1, 2, 3]),
          ),
        );
        store
          ..setProfile(1, profile)
          ..setChatNote(chatId, 'It is winter.');
        chat.send(const [
          MessagePart(PartKind.speech, 'Hi'),
          MessagePart(PartKind.action, 'waves'),
          MessagePart(PartKind.thought, 'secretly terrified'),
        ]);
        await until(settled);
        chat.send(const [MessagePart(PartKind.thought, 'only thinking')]);
        final out = export();
        expect(out.conversation, isNot(contains('terrified')));
        expect(out.conversation, isNot(contains('only thinking')));
        expect(out.conversation, isNot(contains(saved)));
        expect(out.conversation, contains('Hi *waves*'));
        for (final line in out.conversation.split('\n')) {
          expect(jsonDecode(line), isA<Map<String, Object?>>());
        }
        expect(out.layer, isNot(contains('base64')));
        expect(out.layer, contains('ccdefault:'));
        expect(out.layer, isNot(contains('You are playing')));

        final back = SaveExport.open([(name: 'x.zip', bytes: out.zip)]).single;
        expect(back.id, out.save.id);
        expect(back.name, out.save.name);
        expect(back.note, 'It is winter.');
        expect(back.sheet.starts, profile.starts);
        expect(back.card!.art, isNull);
        // On another device, it plays on as if nothing happened.
        final other = StoryStore.inMemory();
        addTearDown(other.close);
        final there = other.addCharacter(back.card!);
        final put = other.putSave(there, back);
        expect(other.putSave(there, back), put);
        final id = other.startFromSave(there, other.saveFile(put));
        expect(other.messages(id).map((it) => jsonEncode(it.toJson())), [
          for (final message in chat.messages) jsonEncode(message.toJson()),
        ]);
        expect(
          momentsIn(other.messages(id), other.moments(id)).single.text,
          saved,
        );
      });

      test('names never collide, and stay the same for one save', () {
        final first = export(), second = export();
        expect(first.save.id, isNot(second.save.id));
        expect(first.fileName, isNot(second.fileName));
        final id = store.saves(1).first.id;
        final before = store.saveFile(id).id;
        store.renameSave(id, 'What / a: *name*?');
        final renamed = SaveExport(store.saveFile(id), user: 'Sam');
        expect(renamed.save.id, before);
        expect(renamed.fileName, startsWith('Mara - What a name - '));
        expect(renamed.fileName, endsWith(before.substring(0, 16)));
      });

      test('files find their match by content, not by name', () async {
        final a = export();
        await say('Something new.');
        final b = export();
        final opened = SaveExport.open([
          file('1.json', a.layer),
          file('2.jsonl', b.conversation),
          file('3.json', b.layer),
          file('4.jsonl', a.conversation),
        ]);
        expect(opened.map((save) => save.id), [a.save.id, b.save.id]);
        // Two that don't belong together stay apart.
        final apart = SaveExport.open([
          file('same.json', a.layer),
          file('same.jsonl', b.conversation),
        ]);
        expect(apart, hasLength(2));
        expect(apart.first.messages, isEmpty);
        expect(apart.last.card, isNull);
      });

      test('either file works alone', () {
        final out = export();
        final layer = SaveExport.open([file('a.json', out.layer)]).single;
        expect(layer.remembered.single.text, saved);
        expect(layer.card!.name, 'Mara');
        final talk = SaveExport.open([
          file('My chat.jsonl', out.conversation),
        ]).single;
        expect(talk.name, 'My chat');
        expect(talk.characterName, 'Mara');
        expect(talk.messages, hasLength(3));
        expect(talk.remembered, isEmpty);
      });

      test('a reply changed in another app loses only its own notes', () async {
        momentAnswer = '{"moments": ["Sam waved."]}';
        await say('Bye now.');
        final out = export();
        final lines = out.conversation.split('\n');
        final last = jsonDecode(lines.last) as Map<String, Object?>;
        lines.last = jsonEncode({...last, 'mes': 'Something else entirely.'});
        final back = SaveExport.open([
          file('${out.fileName}.jsonl', lines.join('\n')),
          file('${out.fileName}.json', out.layer),
        ]).single;
        expect(back.messages.last.reply, 'Something else entirely.');
        expect(back.remembered.single.text, saved);
        expect(back.id, isNot(out.save.id));
      });

      test('saves get their own names', () {
        save(chatId);
        save(chatId);
        store.renameChat(chatId, 'The storm');
        save(chatId);
        save(chatId);
        expect(store.saves(1).map((save) => save.name).toSet(), {
          'Save 1', 'Save 2', 'The storm', 'The storm 2', //
        });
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
        List<Moment> kept() => store.saveFile(save(chatId)).remembered;
        chat.reroll();
        await until(settled);
        expect(kept(), hasLength(1));
        server.words = ['Something else.'];
        chat.reroll();
        await until(settled);
        expect(kept(), isEmpty);
        chat.undo();
        expect(kept(), isNotEmpty);
        chat
          ..undo()
          ..undo();
        expect(kept(), isEmpty);
      });

      test('a branch takes them along', () {
        final second = later(chat);
        expect(next(store.copyChat(chatId)).moments.single.text, saved);
        final branch = next(store.copyChat(second.chatId));
        expect(branch.brought.single.text, saved);
        expect(branch.brought.single.origin, 'Save 1');
      });
    });

    test('chats from other apps open, and broken files do not', () {
      List<SaveFile> read(List<Object?> lines) => SaveExport.open([
        (
          name: 'chat.jsonl',
          bytes: utf8.encode(lines.map(jsonEncode).join('\n')),
        ),
      ]);
      Matcher fails(String text) => throwsA(
        isA<SaveException>().having((it) => it.message, 'it', contains(text)),
      );
      const header = {'user_name': 'Sam', 'character_name': 'Kim'};
      final it = read([
        header,
        {'name': 'Kim', 'is_user': false, 'mes': 'Hi', 'send_date': 'May 1'},
        {'name': 'Sam', 'is_user': true, 'mes': 'Hey *sits*'},
        {'name': 'System', 'is_system': true, 'mes': 'Note'},
        {
          'name': 'Kim',
          'mes': {'message': 'Two, edited'},
          'swipe_id': 1,
          'swipes': [
            {'message': 'One'},
            'Two',
          ],
        },
        {'name': 'Kim', 'mes': 'Odd', 'swipe_id': 7, 'swipes': <String>[]},
      ]).single;
      expect(it.characterName, 'Kim');
      expect(it.messages, hasLength(4));
      expect(it.messages[1].parts, const [
        MessagePart(PartKind.speech, 'Hey'),
        MessagePart(PartKind.action, 'sits'),
      ]);
      expect(it.messages[2].versions, ['One', 'Two, edited']);
      expect(it.messages[3].reply, 'Odd');

      expect(() => read([header]), fails("isn't a save"));
      expect(() => read([1]), fails("isn't a save"));
      expect(
        () => read([
          header,
          {'mes': ''},
        ]),
        fails('damaged'),
      );
      expect(
        () => SaveExport.open([
          (name: 'x.zip', bytes: Uint8List.fromList([0x50, 0x4b, 3, 4, 9])),
        ]),
        throwsA(isA<SaveException>()),
      );
      Map<String, Object?> layer([Map<String, Object?> more = const {}]) => {
        'format': 'roleplay-engine-layer',
        'version': 1,
        'name': 'x',
        'made': '2026-01-01T00:00:00Z',
        'character': {
          'name': 'Kim',
          'description': 'Likes boats.',
          'first_mes': 'My boyfriend left.',
        },
        ...more,
      };
      expect(read([layer()]).single.card!.name, 'Kim');
      expect(
        () => read([
          layer({'version': 9}),
        ]),
        fails('newer version'),
      );
      expect(
        () => read([
          layer({'character': 4}),
        ]),
        fails('damaged'),
      );
      expect(
        () => read([
          layer({
            'moments': [3],
          }),
        ]),
        fails('damaged'),
      );

      final kim = read([layer()]).single.card!;
      SaveFile says(String text) => read([
        header,
        {'name': 'Kim', 'mes': 'My boyfriend left.'},
        {'name': 'Kim', 'mes': text},
      ]).single;
      expect(says('She kissed him.').breaksLockOf(kim), isTrue);
      expect(says('She nods.').breaksLockOf(kim), isFalse);
    });

    test('chats from 0.5.0 keep what they remembered', () async {
      final folder = await Directory.systemTemp.createTemp('saves');
      addTearDown(() => folder.delete(recursive: true));
      final path = '${folder.path}/s.db';
      final old = StoryStore.open(path);
      final id = old.addCharacter(mara);
      final first = old.startChat(id, greetings: ['Hi']);
      final second = old.startChat(id, greetings: ['Hi again']);
      final fresh = old.startChat(id, greetings: ['Hi there']);
      old
        ..renameChat(first, 'Day one')
        ..addMoment(first, 'It rained.')
        ..addMoment(first, 'Undone.', messageId: 1, print: 'other')
        ..close();
      sqlite3.open(path)
        ..execute('ALTER TABLE moments DROP COLUMN origin')
        ..execute('DROP TABLE saves')
        ..execute('ALTER TABLE chats DROP COLUMN settings')
        ..execute('ALTER TABLE jobs DROP COLUMN thinking')
        ..execute('DROP TABLE lorebook_characters')
        ..execute('DROP TABLE lorebooks')
        ..execute('DROP TABLE files')
        ..execute('UPDATE chats SET remembers = ? WHERE id = ?', [
          first,
          second,
        ])
        ..execute('PRAGMA user_version = 4')
        ..close();
      final store = StoryStore.open(path);
      addTearDown(store.close);
      final kept = store.moments(second).single;
      expect((kept.text, kept.origin), ('It rained.', 'Day one'));
      expect(store.moments(first), hasLength(2));
      expect(store.moments(fresh), isEmpty);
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
