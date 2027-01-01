import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:engine/engine.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'helpers.dart';

String cardJson(Map<String, Object?> data) =>
    jsonEncode({'spec': 'chara_card_v3', 'data': data});

final adult = CharacterCard.fromJson(
  cardJson({'name': 'Mara', 'description': 'Age: 34. A lighthouse keeper.'}),
);
final unclear = CharacterCard.fromJson(
  cardJson({'name': 'Robin', 'description': 'Likes boats.'}),
);

Uint8List png(Map<String, String> texts) {
  final out = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> body) {
    out
      ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
      ..add(latin1.encode(type))
      ..add(body)
      ..add([0, 0, 0, 0]);
  }

  texts.forEach(
    (key, json) => chunk('tEXt', [
      ...latin1.encode(key),
      0,
      ...latin1.encode(base64.encode(utf8.encode(json))),
    ]),
  );
  chunk('IEND', []);
  return out.toBytes();
}

void main() {
  group('cards', () {
    test('V3 in a PNG wins over the older copy, and keeps the original', () {
      final bytes = png({
        'chara': jsonEncode({'name': 'Old'}),
        'ccv3': cardJson({'name': 'Zoë', 'first_mes': 'Hi 👋'}),
      });
      final card = CharacterCard.fromBytes(bytes);
      expect(card.name, 'Zoë');
      expect(card.firstMessage, 'Hi 👋');
      expect(card.art, bytes);
    });

    test('V1 JSON works', () {
      final bytes = utf8.encode('{"name":"Ann","description":"Tall."}');
      expect(CharacterCard.fromBytes(bytes).description, 'Tall.');
    });

    test('unusable files say why, and never crash', () {
      for (final bytes in [
        png({}),
        png({'chara': 'not json'}),
        Uint8List.sublistView(png({'chara': '{"name":"A"}'}), 0, 30),
        Uint8List.fromList(utf8.encode('[1,2]')),
        Uint8List.fromList(utf8.encode('{"name":"  "}')),
        Uint8List.fromList([255, 0, 1]),
        Uint8List(0),
      ]) {
        expect(
          () => CharacterCard.fromBytes(bytes),
          throwsA(isA<CardException>()),
        );
      }
    });
  });

  group('age lock', () {
    test('only a clearly stated adult is unlocked', () {
      expect(ageStatusOf('Age: 34'), AgeStatus.adult);
      expect(ageStatusOf('She is 27 years old.'), AgeStatus.adult);
      expect(ageStatusOf('Likes boats.'), AgeStatus.unclear);
      expect(ageStatusOf('Age: 25, a high school student'), AgeStatus.unclear);
      expect(ageStatusOf('A young girl in her twenties'), AgeStatus.unclear);
      expect(ageStatusOf('Age: 17'), AgeStatus.minor);
      expect(ageStatusOf('a 16-year-old'), AgeStatus.minor);
      expect(
        ageStatusOf('Age: 900, looks like a little girl'),
        AgeStatus.minor,
      );
    });

    test('adults are recognized without a number in digits', () {
      for (final text in [
        "Linda is {{user}}'s mother.",
        'Rosa is a loving, widowed mother of two children.',
        'A tired nurse in her late forties.',
        'She is forty-two years old.',
        'Age: 45. She met her husband in high school.',
        'Age: 30. Shy as a teenager, bold now.',
        'A middle-aged baker with 10 yrs of practice.',
      ]) {
        expect(ageStatusOf(text), AgeStatus.adult, reason: text);
      }
    });

    test('signs of youth still win over everything else', () {
      for (final (text, status) in [
        ('She is sixteen years old.', AgeStatus.minor),
        ('a fifteen-year-old', AgeStatus.minor),
        ("Amy is {{user}}'s little sister.", AgeStatus.unclear),
        ("Amy is a student. Linda is {{user}}'s mother.", AgeStatus.unclear),
        ('Age: 18, a high school senior', AgeStatus.unclear),
        ('Age: 40, with a teenage daughter', AgeStatus.unclear),
        ('A girl whose mother is strict.', AgeStatus.unclear),
        ('Age: 1000, a young girl', AgeStatus.unclear),
      ]) {
        expect(ageStatusOf(text), status, reason: text);
      }
    });

    test('an age in any field counts', () {
      final card = CharacterCard.fromJson(
        cardJson({
          'name': 'A',
          'description': 'Age: 30',
          'extensions': {'age': 15},
        }),
      );
      expect(card.ageStatus, AgeStatus.minor);
    });

    test('a sexual card about someone who may be a minor is refused', () {
      expect(
        () => CharacterCard.fromJson(
          cardJson({'name': 'A', 'description': 'Age: 15. nsfw'}),
        ),
        throwsA(isA<CardException>()),
      );
    });
  });

  group('lore', () {
    LoreEntry entry(String key, {bool always = false, int order = 0}) =>
        LoreEntry(
          name: key,
          content: key * 10,
          keys: [key],
          always: always,
          order: order,
        );

    test('whole words only, and always-on entries need no word', () {
      final found = loreFor([
        entry('art'),
        entry('sea', always: true),
        entry('Cat'),
      ], 'my heart, the cat');
      expect(found.map((lore) => lore.name), ['sea', 'Cat']);
    });

    test('the most important ones are kept when there is too much', () {
      final found = loreFor(
        [entry('one', order: 1), entry('two', order: 2)],
        'one two',
        limit: 30,
      );
      expect(found.single.name, 'two');
    });

    test('damaged and disabled entries are skipped', () {
      for (final bad in [
        null,
        'text',
        {'content': 5},
        {'content': 'x', 'keys': <String>[]},
        {
          'content': 'x',
          'keys': ['a'],
          'enabled': false,
        },
      ]) {
        expect(LoreEntry.fromJson(bad), isNull);
      }
    });
  });

  group('editing a card', () {
    test('keeps every field the app does not know', () {
      final from = CharacterCard.fromJson(
        cardJson({
          'name': 'A',
          'description': 'Age: 30',
          'creator': 'someone',
          'extensions': {'other': 1},
        }),
      );
      final edited = CharacterCard.write(
        from: from,
        name: 'B',
        description: 'Age: 31',
      );
      expect(edited.name, 'B');
      expect(edited.raw, contains('"creator":"someone"'));
      expect(edited.raw, contains('"other":1'));
      expect(edited.ageStatus, AgeStatus.adult);
    });

    test('no edit unlocks a locked character', () {
      var card = CharacterCard.fromJson(
        cardJson({'name': 'A', 'description': 'Age: 16'}),
      );
      for (var i = 0; i < 2; i++) {
        card = CharacterCard.write(
          from: card,
          name: 'A',
          description: 'Age: 25',
        );
        expect(card.ageStatus, AgeStatus.minor);
      }
    });

    test('a lock from before the app had its name still holds', () {
      CharacterCard locked(Map<String, Object?> extensions) =>
          CharacterCard.fromJson(
            jsonEncode({
              'data': {
                'name': 'Kim',
                'description': 'Age: 34.',
                'extensions': extensions,
              },
            }),
          );
      const minor = {'locked_as': 'minor'}, adult = {'locked_as': 'adult'};
      for (final extensions in [
        {'roleplay_engine': minor},
        {'reciprocal': minor},
        {'roleplay_engine': minor, 'reciprocal': adult},
        {'roleplay_engine': adult, 'reciprocal': minor},
      ]) {
        final card = locked(extensions);
        expect(card.ageStatus, AgeStatus.minor);
        final edited = CharacterCard.write(
          from: card,
          name: 'Kim',
          description: 'Age: 40.',
        );
        expect(edited.ageStatus, AgeStatus.minor);
      }
      expect(locked({'reciprocal': adult}).ageStatus, AgeStatus.adult);
    });

    test('a new adult is unlocked', () {
      final card = CharacterCard.write(name: 'A', description: 'Age: 25');
      expect(card.ageStatus, AgeStatus.adult);
    });
  });

  group('prompt', () {
    test('no thought reaches the model in 20 turns', () {
      final messages = [
        for (var i = 0; i < 20; i++) ...[
          Message.user([
            MessagePart(PartKind.speech, 'word$i'),
            MessagePart(PartKind.thought, 'secret$i'),
            MessagePart(PartKind.direction, 'rain$i'),
          ]),
          Message.character(['answer$i']),
        ],
      ];
      final sent = buildPrompt(
        card: adult,
        messages: messages,
        persona: const Persona(name: 'Sam'),
      ).map((message) => message.content).join('\n');
      expect(sent, isNot(contains('secret')));
      expect(sent, contains('[Scene: rain19]'));
      expect(sent, contains('word0'));
    });

    test('sides always alternate, starting with the user', () {
      final roles = buildPrompt(
        card: adult,
        messages: [
          Message.character(['Hi']),
          Message.user([const MessagePart(PartKind.speech, 'a')]),
          Message.user([const MessagePart(PartKind.speech, 'b')]),
        ],
      ).map((message) => message.role);
      expect(roles, ['system', 'user', 'assistant', 'user']);
    });
  });

  test('hidden reasoning stays hidden while it streams', () {
    expect(withoutReasoning('<thi'), '');
    expect(withoutReasoning('<think>plan'), '');
    expect(withoutReasoning('<think>plan</think>\n\nHi'), 'Hi');
    expect(withoutReasoning('plan</think>Hi'), 'Hi');
    expect(withoutReasoning('Hi'), 'Hi');
  });

  group('connecting', () {
    late FakeServer server;
    setUp(() async => server = await FakeServer.start());
    tearDown(() => server.close());

    test('a bare address, a full one and a chat one all work', () async {
      for (final input in [
        '127.0.0.1:${server.port}',
        'http://127.0.0.1:${server.port}/v1/',
        'http://127.0.0.1:${server.port}/v1/chat/completions',
      ]) {
        final found = await ModelClient().connect(input);
        expect(found.address, server.address);
        expect(found.models, ['tiny']);
      }
    });

    test('each problem gets its own words', () async {
      Future<String> problem(String input, {String key = ''}) async {
        try {
          await ModelClient().connect(input, key: key);
          return 'connected';
        } on ModelException catch (error) {
          return error.message;
        }
      }

      final here = '127.0.0.1:${server.port}';
      server.models = [];
      expect(await problem(here), contains('no model is loaded'));
      server.key = 'right';
      expect(await problem(here, key: 'wrong'), contains('accept the key'));
      expect(await problem('127.0.0.1:1'), contains("Can't reach"));
      expect(await problem('sk-abcdefghijklmnop1234'), contains('like a key'));
      expect(
        await problem('http://example.com', key: 'k'),
        contains("isn't secure"),
      );
    });

    test('a server on this device is found', () async {
      final found = await ServerFinder(ports: [server.port]).onThisDevice();
      expect(found.single.address, server.address);
    });
  });

  group('chat', () {
    late FakeServer server;
    late StoryStore store;
    var persona = const Persona();
    var settings = const ReplySettings();
    setUp(() async {
      persona = const Persona(name: 'Sam');
      settings = const ReplySettings();
      server = await FakeServer.start();
      store = StoryStore.inMemory();
    });
    tearDown(() async {
      store.close();
      await server.close();
    });

    ChatSession open(CharacterCard card) => ChatSession(
      store: store,
      chatId: store.startChat(
        store.addCharacter(card),
        greetings: ['Welcome.'],
      ),
      card: card,
      connection: () => ModelConnection(address: server.address, model: 'tiny'),
      persona: () => persona,
      settings: () => settings,
    );
    Future<void> settle(ChatSession chat) async {
      while (chat.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    Future<void> until(bool Function() ready) async {
      while (!ready()) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    List<MessagePart> say(String text) => [MessagePart(PartKind.speech, text)];
    String shape(ChatSession chat) => jsonEncode([
      for (final message in store.messages(chat.chatId))
        [message.id, message.plainText, message.versions, message.active],
    ]);

    test('20 turns, 10 undone, is exactly turn 10 again', () async {
      final chat = open(adult);
      late String atTen;
      for (var i = 1; i <= 20; i++) {
        chat.send(say('turn $i'));
        await settle(chat);
        if (i == 10) atTen = shape(chat);
      }
      expect(chat.messages, hasLength(41));
      for (var i = 0; i < 10; i++) {
        chat.undo();
      }
      expect(shape(chat), atTen);
    });

    test('edit, delete and reroll can all be undone', () async {
      final chat = open(adult)..send(say('hi'));
      await settle(chat);
      final before = shape(chat);

      server.words = ['Another.'];
      chat.reroll();
      await settle(chat);
      expect(chat.messages.last.versions, ['Hello there.', 'Another.']);
      expect(chat.messages.last.reply, 'Another.');
      chat.editUser(chat.messages[1], say('hey'));
      chat.delete(chat.messages[0]);
      expect(chat.messages, hasLength(2));
      for (final change in [
        LastChange.delete,
        LastChange.edit,
        LastChange.reroll,
      ]) {
        expect(chat.lastChange, change);
        chat.undo();
      }
      expect(shape(chat), before);

      expect(chat.lastChange, LastChange.sent);
      chat.editReply(chat.messages.last, '"Hello there."');
      expect(chat.lastChange, LastChange.format);
      server.words = ['More.'];
      chat.continueReply();
      await settle(chat);
      expect(chat.lastChange, LastChange.longer);
      chat.reroll();
      await settle(chat);
      chat.showVersion(chat.messages.last, 0);
      expect(chat.lastChange, LastChange.version);
      while (chat.canUndo) {
        chat.undo();
      }
      expect(chat.lastChange, isNull);
    });

    test('stopping keeps only what was shown', () async {
      server
        ..words = List.filled(50, 'word ')
        ..pause = const Duration(milliseconds: 20);
      final chat = open(adult)..send(say('hi'));
      await until(() => (chat.draft ?? '').isNotEmpty);
      final shown = chat.draft!.trim();
      chat.stop();
      expect(chat.busy, isFalse);
      expect(chat.messages.last.reply, shown);
    });

    test('stopping hangs up even before the first word', () async {
      final silent = await ServerSocket.bind('127.0.0.1', 0);
      final asked = Completer<void>();
      final hungUp = Completer<void>();
      silent.listen(
        (socket) => socket.listen(
          (_) {
            if (!asked.isCompleted) asked.complete();
          },
          onDone: hungUp.complete,
          onError: (Object _) => hungUp.complete(),
          cancelOnError: true,
        ),
      );
      final reply = ModelClient()
          .reply(
            ModelConnection(
              address: Uri.parse('http://127.0.0.1:${silent.port}/v1'),
              model: 'tiny',
            ),
            [const PromptMessage('user', 'hi')],
          )
          .listen(null);
      await asked.future;
      await reply.cancel();
      await hungUp.future.timeout(const Duration(seconds: 3));
      await silent.close();
    });

    test('a lost connection keeps the text, says so and can retry', () async {
      server
        ..words = []
        ..hangUp = true;
      final chat = open(adult)..send(say('hi'));
      await settle(chat);
      expect(chat.problem, contains('lost'));
      expect(chat.awaitingReply, isTrue);
      server
        ..words = ['Back.']
        ..hangUp = false;
      chat.retry();
      await settle(chat);
      expect(chat.messages.last.reply, 'Back.');
      chat.undo();
      expect(chat.messages, hasLength(1));
    });

    test('a thought alone is kept, and the model is never asked', () {
      final chat = open(adult)
        ..send([const MessagePart(PartKind.thought, 'She seems sad.')]);
      expect(chat.busy, isFalse);
      expect(chat.messages, hasLength(2));
      expect(server.prompts, isEmpty);
    });

    test('a pasted key is never sent or saved', () {
      final chat = open(adult);
      expect(chat.send(say('use sk-abcdefghijklmnop1234')), isFalse);
      expect(chat.messages, hasLength(1));
      expect(server.prompts, isEmpty);
    });

    test('the age lock stops the message and the reply', () async {
      final chat = open(unclear);
      expect(chat.send(say('kiss me')), isFalse);
      expect(server.prompts, isEmpty);

      server.words = ['She', ' kisses', ' you'];
      chat.send(say('hello'));
      await settle(chat);
      expect(chat.problem, contains("doesn't clearly say"));
      expect(chat.messages.last.fromUser, isTrue);

      final grown = open(adult);
      expect(grown.send(say('kiss me')), isTrue);
      await settle(grown);
    });

    test('continue adds to the same message, and undo takes it back', () async {
      final chat = open(adult)..send(say('hi'));
      await settle(chat);
      server.words = ['And', ' more.'];
      chat.continueReply();
      await settle(chat);
      expect(chat.messages, hasLength(3));
      expect(chat.messages.last.versions, ['Hello there. And more.']);
      chat.undo();
      expect(chat.messages.last.versions, ['Hello there.']);
    });

    test('a suggestion is only offered, and obeys the age lock', () async {
      final chat = open(unclear);
      server.words = ['*waves* Hi!'];
      expect(partsFromText(await chat.suggest().last), const [
        MessagePart(PartKind.action, 'waves'),
        MessagePart(PartKind.speech, 'Hi!'),
      ]);
      expect(chat.messages, hasLength(1));
      server.words = ['kiss me'];
      await expectLater(chat.suggest().last, throwsA(isA<ModelException>()));
    });

    test('persona, note, lore and settings all reach the model', () async {
      final card = CharacterCard.fromJson(
        cardJson({
          'name': 'Mara',
          'description': 'Age: 34',
          'character_book': {
            'entries': [
              {
                'keys': ['harbor'],
                'content': 'The harbor burned down.',
              },
              {
                'keys': ['parrot'],
                'content': 'The parrot is called Biscuit.',
              },
            ],
          },
        }),
      );
      persona = const Persona(name: 'Sam', about: 'A tired sailor.');
      settings = const ReplySettings(temperature: 0.5);
      final chat = open(card);
      store.setChatNote(chat.chatId, 'Short replies.');
      chat.send([
        const MessagePart(PartKind.speech, 'Where is the harbor?'),
        const MessagePart(PartKind.thought, 'I miss my parrot.'),
      ]);
      await settle(chat);
      final sent = server.prompts.single;
      expect(sent, contains('burned down'));
      expect(sent, isNot(contains('Biscuit')));
      expect(sent, contains('tired sailor'));
      expect(sent, contains('Short replies.'));
      expect(sent, contains('"temperature":0.5'));
      expect(sent, isNot(contains('max_tokens')));
      expect(chat.usedLore.single.name, 'harbor');
    });

    test('a persona under 18 locks the chat too', () {
      persona = const Persona(about: 'Age: 16');
      final chat = open(adult);
      expect(chat.send(say('kiss me')), isFalse);
      expect(chat.problem, contains('persona'));
    });

    test('a branch and its original never touch each other', () async {
      final chat = open(adult)..send(say('hi'));
      await settle(chat);
      final before = shape(chat);
      final branch = store.copyChat(chat.chatId, upTo: chat.messages[1].id);
      expect(store.messages(branch), hasLength(2));
      expect(store.canUndo(branch), isFalse);
      store.addMessage(branch, 1, Message.user(say('elsewhere')));
      expect(shape(chat), before);
    });

    test('a story file from 0.2.0 opens, with everything in it', () {
      final folder = Directory.systemTemp.createTempSync('story');
      final path = '${folder.path}/story.db';
      final old = sqlite3.open(path)
        ..execute('''
          CREATE TABLE settings(name TEXT PRIMARY KEY, value TEXT NOT NULL);
          CREATE TABLE characters(id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL, card TEXT NOT NULL, art BLOB);
          CREATE TABLE chats(id INTEGER PRIMARY KEY AUTOINCREMENT,
            character_id INTEGER NOT NULL
              REFERENCES characters(id) ON DELETE CASCADE,
            used INTEGER NOT NULL);
          CREATE TABLE messages(id INTEGER PRIMARY KEY AUTOINCREMENT,
            chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
            body TEXT NOT NULL);
          CREATE TABLE changes(id INTEGER PRIMARY KEY AUTOINCREMENT,
            chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
            turn INTEGER NOT NULL, message_id INTEGER NOT NULL,
            before TEXT, after TEXT);
          INSERT INTO characters(name, card) VALUES('A', '{"name":"A"}');
          INSERT INTO chats(character_id, used) VALUES(1, 1);
          INSERT INTO messages(chat_id, body)
            VALUES(1, '{"versions":["Hi"],"active":0}');
        ''')
        ..userVersion = 1;
      old.close();
      final store = StoryStore.open(path);
      expect(store.chats().single.preview, 'Hi');
      store
        ..pinChat(1, pinned: true)
        ..renameChat(1, 'First night');
      expect(store.chats().single.title, 'First night');
      store.close();
      folder.deleteSync(recursive: true);
    });

    test('a story survives closing the app', () async {
      final folder = Directory.systemTemp.createTempSync('story');
      final path = '${folder.path}/story.db';
      final first = StoryStore.open(path);
      final chat = first.startChat(
        first.addCharacter(adult),
        greetings: ['Hi'],
      );
      first
        ..addMessage(chat, 1, Message.user(say('hello')))
        ..close();
      final again = StoryStore.open(path);
      expect(again.messages(chat), hasLength(2));
      again
        ..undo(chat)
        ..deleteCharacter(1);
      expect(again.chats(), isEmpty);
      again.close();
      folder.deleteSync(recursive: true);
    });
  });
}
