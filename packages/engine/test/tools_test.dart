import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:engine/engine.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// An adult, so nothing here is about the age lock unless it says so.
CharacterCard card({String extra = ''}) => CharacterCard.write(
  name: 'Ana',
  description: 'Ana is 30 years old. $extra',
  firstMessage: 'Hi.',
);

class Chat {
  Chat._(this.server, this.store, this.id, CharacterCard who) {
    session = ChatSession(
      store: store,
      chatId: id,
      card: who,
      connection: () => ModelConnection(address: server.address, model: 'tiny'),
      persona: () => const Persona(name: 'Sam'),
      settings: () => settings,
      preset: () => preset,
      rules: () => rules,
    );
    addTearDown(() async {
      session.close();
      store.close();
      await server.close();
    });
  }

  static Future<Chat> open([CharacterCard? who]) async {
    final store = StoryStore.inMemory();
    final it = who ?? card();
    return Chat._(
      await FakeServer.start(),
      store,
      store.startChat(store.addCharacter(it), greetings: it.greetings),
      it,
    );
  }

  final FakeServer server;
  final StoryStore store;
  final int id;
  late final ChatSession session;
  ReplySettings settings = const ReplySettings();
  Preset? preset;
  List<TextRule> rules = [];

  Future<void> idle() async {
    while (session.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<void> say(String text) async {
    session.send([MessagePart(PartKind.speech, text)]);
    await idle();
  }

  Map<String, Object?> get lastRequest =>
      jsonDecode(server.prompts.last) as Map<String, Object?>;
}

final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, ...List.filled(20, 7)]);

void main() {
  group('pictures and documents:', () {
    test('both reach the model, and undo takes them back', () async {
      final chat = await Chat.open();
      chat.session.send(
        const [MessagePart(PartKind.speech, 'Look.')],
        files: [
          NewFile.picture('cat.jpg', jpeg),
          NewFile.document('list.txt', 'Bread and salt'),
        ],
      );
      await chat.idle();
      final content =
          ((chat.lastRequest['messages']! as List).last as Map)['content']
              as List;
      expect((content.first as Map)['text'], contains('Bread and salt'));
      expect((content.first as Map)['text'], endsWith('Look.'));
      expect(
        ((content.last as Map)['image_url'] as Map)['url'],
        'data:image/jpeg;base64,${base64Encode(jpeg)}',
      );
      // Notes and moments only know that something was shown.
      expect(
        storyText(chat.session.messages, 'Ana', 'Sam'),
        contains('[Shows a picture: cat.jpg]'),
      );
      chat.session.undo();
      expect(chat.session.messages, hasLength(1));
    });

    test('a file alone is a message', () async {
      final chat = await Chat.open();
      expect(chat.session.send(const []), isFalse);
      expect(
        chat.session.send(const [], files: [NewFile.picture('a.jpg', jpeg)]),
        isTrue,
      );
      await chat.idle();
      expect(chat.session.messages.last.fromUser, isFalse);
    });

    test('a model that cannot see still answers, and says so', () async {
      final chat = await Chat.open();
      chat.server.answer = (prompt) =>
          prompt.contains('image_url') ? '' : 'What is it?';
      chat.session.send(const [], files: [NewFile.picture('cat.jpg', jpeg)]);
      await chat.idle();
      expect(chat.session.messages.last.reply, 'What is it?');
      expect(chat.session.problem, contains("can't see pictures"));
      expect(chat.server.prompts.last, contains('[Shows a picture: cat.jpg]'));
      final asked = chat.server.prompts.length;
      await chat.say('A cat!');
      expect(chat.server.prompts, hasLength(asked + 1));
      expect(chat.session.problem, isNull);
    });

    test('a long document is cut, and only the latest pictures go', () {
      final store = StoryStore.inMemory();
      addTearDown(store.close);
      final long = store.addFile(NewFile.document('long.txt', 'word ' * 9000));
      final pictures = [
        for (var i = 0; i < 5; i++)
          store.addFile(
            NewFile.picture('$i.jpg', Uint8List.fromList([...jpeg, i])),
          ),
      ];
      final sent = buildPrompt(
        card: card(),
        messages: [
          Message.user(const [], files: [long], id: 1),
          for (final (index, picture) in pictures.indexed)
            Message.user(const [], files: [picture], id: index + 2),
        ],
        fileOf: store.file,
      );
      expect(sent.last.pictures, hasLength(4));
      expect(sent.last.pictures.last.last, 4);
      expect(sent.last.content, contains('The rest is left out'));
      expect(sent.last.content.length, lessThan(26000));
    });

    test('they stay with a save, also through a file', () async {
      final chat = await Chat.open();
      chat.session.send(
        const [MessagePart(PartKind.speech, 'Look.')],
        files: [
          NewFile.picture('cat.jpg', jpeg),
          NewFile.document('list.txt', 'Bread'),
        ],
      );
      await chat.idle();
      final save = chat.store.saveFile(chat.store.addSave(chat.id));
      final out = SaveExport(save, user: 'Sam');
      expect(out.conversation, contains('[Shows a picture: cat.jpg]'));
      final back = SaveExport.open([(name: 'a.zip', bytes: out.zip)]).single;
      expect(back.id, save.id);
      final other = StoryStore.inMemory();
      addTearDown(other.close);
      final who = other.addCharacter(back.card!);
      other.putSave(who, back);
      final id = other.startFromSave(who, back);
      final files = other.messages(id)[1].files;
      expect(other.file(files.first.id), jpeg);
      expect(utf8.decode(other.file(files.last.id)!), 'Bread');
    });

    test('nobody checks a picture for the age lock, so none is sent', () async {
      final chat = await Chat.open(
        CharacterCard.write(name: 'Kim', description: 'A baker.'),
      );
      final sent = chat.session.send(
        const [],
        files: [NewFile.picture('a.jpg', jpeg)],
      );
      expect(sent, isFalse);
      expect(chat.session.problem, contains("can't be checked"));
      expect(
        chat.session.send(
          const [],
          files: [NewFile.document('a.txt', 'They kiss.')],
        ),
        isFalse,
      );
    });

    test('text and Word files are read, and others say why not', () {
      final word = ZipEncoder().encodeBytes(
        Archive()..add(
          ArchiveFile.string(
            'word/document.xml',
            '<w:document><w:p><w:r><w:t>Salt &amp; bread</w:t></w:r></w:p>'
                '<w:p><w:r><w:t xml:space="preserve">Two</w:t></w:r></w:p>'
                '</w:document>',
          ),
        ),
      );
      expect(documentText('a.docx', word), 'Salt & bread\nTwo');
      expect(documentText('a.md', utf8.encode('# Hi')), '# Hi');
      for (final (name, bytes) in [
        ('a.pdf', utf8.encode('%PDF')),
        ('a.docx', utf8.encode('no')),
        ('a.txt', jpeg),
        ('a.txt', Uint8List(0)),
      ]) {
        expect(() => documentText(name, bytes), throwsA(isA<FileException>()));
      }
    });
  });

  test('only reply settings the user changed are sent', () async {
    final chat = await Chat.open();
    await chat.say('Hello');
    expect(
      chat.lastRequest.keys,
      unorderedEquals(['model', 'stream', 'messages']),
    );
    chat.settings = const ReplySettings()
        .having('topP', 0.9)
        .having('topK', 40)
        .having('repeatPenalty', 1.1);
    await chat.say('And now?');
    expect(chat.lastRequest, containsPair('top_p', 0.9));
    expect(chat.lastRequest, containsPair('top_k', 40));
    expect(chat.lastRequest, containsPair('repeat_penalty', 1.1));
    expect(chat.lastRequest, isNot(contains('min_p')));
    expect(chat.settings.having('topK', null).topK, isNull);
  });

  test('thinking is kept with its reply, and no model is sent it', () async {
    final chat = await Chat.open();
    chat.server.words = ['<think>She sounds', ' kind.</think>', 'Hello!'];
    await chat.say('Hi Ana');
    final reply = chat.session.messages.last;
    expect(reply.reply, 'Hello!');
    expect(chat.session.thinkingOf(reply), 'She sounds kind.');

    chat.server.words = ['Yes?'];
    chat.session.reroll();
    await chat.idle();
    expect(chat.session.thinkingOf(chat.session.messages.last), '');
    chat.session.showVersion(chat.session.messages.last, 0);
    expect(
      chat.session.thinkingOf(chat.session.messages.last),
      'She sounds kind.',
    );
    await chat.say('Go on');
    expect(chat.server.prompts.join(), isNot(contains('sounds kind')));
    final save = chat.store.saveFile(chat.store.addSave(chat.id));
    expect(jsonEncode(save.toJson()), isNot(contains('sounds kind')));
  });

  test('a model that only thinks says so', () async {
    final chat = await Chat.open();
    chat.server.words = ['<think>Hmm, let me see'];
    await chat.say('Hi');
    expect(chat.session.problem, contains('only thought'));
  });

  group('macros:', () {
    test('dice, picks and dates', () {
      final now = DateTime(2026, 12, 31, 9, 5);
      String fill(String text) => fillMacros(text, seed: 1, now: now);
      expect(
        fill('{{date}}, {{weekday}} {{time}} {{isodate}}'),
        '31 December 2026, Thursday 09:05 2026-12-31',
      );
      for (var i = 0; i < 200; i++) {
        final roll = int.parse(fillMacros('{{roll:2d6+1}}'));
        expect(roll, inInclusiveRange(3, 13));
        expect(int.parse(fillMacros('{{roll 20}}')), inInclusiveRange(1, 20));
      }
      expect(['red', 'blue'], contains(fill('{{random:red, blue}}')));
      expect(['a, b', 'c'], contains(fill('{{pick::a, b::c}}')));
      expect(fill('{{pick:a,b,c,d,e,f}}'), fill('{{pick:a,b,c,d,e,f}}'));
      expect(fill('a{{// a note}}b'), 'ab');
      // Names, and what nobody knows, are left alone.
      for (final text in ['{{char}}', '{{user}}', '{{what}}', '{{roll:x}}']) {
        expect(fill(text), text);
      }
    });

    test('a throw in a message stays the same from then on', () async {
      final chat = await Chat.open();
      await chat.say('I throw {{roll:1d999999}}.');
      final said = chat.session.messages[1].plainText;
      expect(said, matches(RegExp(r'^I throw \d+\.$')));
      expect(chat.server.prompts.last, contains(said));
    });
  });

  group('text rules:', () {
    test('change what is shown or sent, never what is saved', () async {
      final chat = await Chat.open();
      chat.rules = [
        TextRule(name: 'a', find: 'hello', replace: 'Hey', sent: false),
        TextRule(
          name: 'b',
          find: r'(\w+) there',
          replace: r'$1 everywhere',
          isPattern: true,
          shown: false,
          sent: true,
        ),
        TextRule(name: 'off', find: 'Hello', replace: 'No', on: false),
      ];
      await chat.say('hello you');
      final reply = chat.session.messages.last;
      expect(reply.reply, 'Hello there.');
      expect(chat.session.shown(reply.reply, mine: false), 'Hey there.');
      expect(chat.session.shown('hello', mine: true), 'hello');
      await chat.say('Go on');
      expect(chat.server.prompts.last, contains('Hello everywhere.'));
    });

    test('cannot get around the age lock', () {
      final rules = [
        TextRule(name: 'x', find: 'hug', replace: 'kiss', sent: true),
      ];
      for (final toModel in [true, false]) {
        String run({required bool locked}) => withRules(
          'They hug.',
          rules,
          toModel: toModel,
          mine: false,
          locked: locked,
        );
        expect(run(locked: false), 'They kiss.');
        expect(run(locked: true), 'They hug.');
      }
    });

    test('a pattern that would freeze the app is found', () async {
      TextRule rule(String find) =>
          TextRule(name: '', find: find, isPattern: true);
      expect(await rule(r'(a+)+$').check(), contains('freeze'));
      expect(await rule(r'(\s*\w+\s*)*!').check(), contains('freeze'));
      expect(await rule(r'(').check(), contains('correctly'));
      expect(await rule('').check(), isNotNull);
      expect(await rule(r'\*([^*]+)\*').check(), isNull);
    });

    test('scripts from SillyTavern open', () {
      final rule = TextRule.fromScript({
        'scriptName': 'Names',
        'findRegex': r'/"ana (\w+)"/gi',
        'replaceString': r'<$1> {{match}}',
        'placement': [2],
        'promptOnly': true,
      })!;
      expect((rule.sent, rule.shown, rule.mine), (true, false, false));
      expect(rule.apply('"Ana Lee"'), '<Lee> "Ana Lee"');
      expect(TextRule.fromScript({'a': 1}), isNull);
    });
  });

  group('presets:', () {
    test('both parts reach the model, the last one at the end', () async {
      final chat = await Chat.open();
      chat.preset = const Preset(
        name: 'Short',
        instructions: 'Write like a poet.',
        last: 'Two sentences, {{char}}.',
      );
      await chat.say('Hello');
      final sent = chat.lastRequest['messages']! as List;
      expect((sent.first as Map)['content'], contains('like a poet'));
      expect(
        (sent.last as Map)['content'],
        'Hello\n\n[Scene: Two sentences, Ana.]',
      );
    });

    test('a locked character never gets the lines that would break it', () {
      const text = 'Be brief.\nBe very sexual.';
      expect(presetText(text, locked: true), 'Be brief.');
      expect(presetText(text, locked: false), text);
    });

    test('presets from SillyTavern open', () {
      final preset = Preset.read({
        'temperature': 0.8,
        'top_p': 1,
        'top_k': 0,
        'min_p': 0.05,
        'openai_max_tokens': 500,
        'prompts': [
          {'identifier': 'main', 'content': 'Write well.'},
          {'identifier': 'chatHistory', 'marker': true},
          {'identifier': 'off', 'content': 'Unused.'},
          {'identifier': 'jailbreak', 'content': 'Stay in character.'},
        ],
        'prompt_order': [
          {
            'character_id': 100001,
            'order': [
              {'identifier': 'main', 'enabled': true},
              {'identifier': 'off', 'enabled': false},
              {'identifier': 'chatHistory', 'enabled': true},
              {'identifier': 'jailbreak', 'enabled': true},
            ],
          },
        ],
      }, name: 'Mine')!;
      expect(preset.instructions, 'Write well.');
      expect(preset.last, 'Stay in character.');
      expect(preset.replies!.toJson(), {
        'temperature': 0.8,
        'maxTokens': 500,
        'contextTokens': 12000,
        'topP': null,
        'topK': null,
        'minP': 0.05,
        'repeatPenalty': null,
      });
      expect(Preset.read(preset.toJson(), name: '')!.last, preset.last);
      expect(Preset.read({'a': 1}, name: ''), isNull);
    });
  });

  group('a card from a link:', () {
    test('pages of known sites lead to their files', () {
      String? at(String link) => cardFileAt(link)?.toString();
      expect(
        at('https://chub.ai/characters/some-one/ana-1a2b?x=1'),
        'https://avatars.charhub.io/avatars/some-one/ana-1a2b/chara_card_v2.png',
      );
      expect(
        at('realm.risuai.net/character/12-ab'),
        'https://realm.risuai.net/api/v1/download/png-v3/12-ab'
        '?non_commercial=true',
      );
      expect(
        at('https://github.com/a/b/blob/main/x%20y.png'),
        'https://raw.githubusercontent.com/a/b/main/x%20y.png',
      );
      expect(at('https://a.org/x.png'), 'https://a.org/x.png');
      for (final link in ['', 'hello', 'file:///c:/x.y', 'ftp://a.org/x']) {
        expect(at(link), isNull, reason: link);
      }
    });

    test('the file is downloaded, and problems are said plainly', () async {
      Future<Object> get(http.Response response) => cardFromLink(
        'a.org/ana.json',
        newClient: () => MockClient((_) async => response),
      ).then<Object>((file) => file, onError: (Object error) => error);
      final raw = card().raw;
      final file =
          await get(http.Response(raw, 200))
              as ({String name, Uint8List bytes});
      expect(file.name, 'ana.json');
      expect(CharacterCard.fromBytes(file.bytes).name, 'Ana');
      for (final (response, words) in [
        (http.Response('', 404), 'no card'),
        (http.Response('', 403), 'browser'),
        (http.Response('', 500), '500'),
        (
          http.Response('<html>', 200, headers: {'content-type': 'text/html'}),
          'a page',
        ),
      ]) {
        expect(
          await get(response),
          isA<CardException>().having((e) => e.message, 'why', contains(words)),
        );
      }
    });
  });

  group('translation:', () {
    test('leaves the story alone, and no save carries it', () async {
      final chat = await Chat.open();
      await chat.say('Hello');
      final reply = chat.session.messages.last;
      chat.server.answer = (prompt) =>
          prompt.contains('You translate') ? 'Hola.' : 'Hello there.';
      expect(await chat.session.translate(reply, 'Spanish'), isTrue);
      expect(chat.session.translationOf(reply, 'Spanish'), 'Hola.');
      expect(chat.session.translationOf(reply, 'French'), isNull);
      expect(chat.session.messages.last.reply, reply.reply);
      await chat.say('Go on');
      expect(chat.server.prompts.last, isNot(contains('Hola')));
      final save = chat.store.saveFile(chat.store.addSave(chat.id));
      expect(
        SaveExport(save, user: 'Sam').conversation,
        isNot(contains('Hola')),
      );
      // Another wording needs its own translation.
      chat.session.reroll();
      await chat.idle();
      expect(
        chat.session.translationOf(chat.session.messages.last, 'Spanish'),
        isNull,
      );
    });

    test('stays inside the age lock', () async {
      final chat = await Chat.open(
        CharacterCard.write(name: 'Kim', description: 'A baker.'),
      );
      await chat.say('Hello');
      chat.server.answer = (_) => 'They kiss.';
      final reply = chat.session.messages.last;
      expect(await chat.session.translate(reply, 'Spanish'), isFalse);
      expect(chat.session.translationOf(reply, 'Spanish'), isNull);
      expect(chat.session.problem, isNotNull);
    });
  });

  test('every card field can be written, and the rest is kept', () {
    final from = CharacterCard.fromJson(
      jsonEncode({
        'spec': 'chara_card_v2',
        'data': {
          'name': 'Ana',
          'description': 'Ana is 30 years old.',
          'extensions': {'other_app': 1},
        },
      }),
    );
    final card = CharacterCard.write(
      from: from,
      otherOpenings: ['Hey.'],
      tags: ['calm', 'sea'],
      systemPrompt: '{{original}} Write in short lines.',
      lastInstructions: 'Never rhyme.',
      creator: 'Sam',
      creatorNotes: 'My first card',
      version: '2',
      lore: const LoreBook(
        entries: [
          {
            'keys': ['tide'],
            'content': 'The tide is late.',
          },
        ],
      ),
    );
    expect(card.description, from.description);
    expect(card.raw, contains('other_app'));
    expect(card.greetings, ['Hey.']);
    expect(card.tags, ['calm', 'sea']);
    expect(card.instructions, 'Write in short lines.\n\nNever rhyme.');
    expect((card.creator, card.version), ('Sam', '2'));
    expect(card.lorebook.single.content, 'The tide is late.');
    final sent = buildPrompt(card: card, messages: const []).first.content;
    expect(sent, contains('Never rhyme.'));
    expect(sent, isNot(contains('My first card')));
  });

  test('what is known about an opening stays with its text', () {
    const known = Profile(
      starts: {
        0: {'mood': 'calm'},
        1: {'mood': 'cold'},
      },
    );
    expect(known.withOpenings(['a', 'b'], ['b', 'c']).starts, {
      0: {'mood': 'cold'},
    });
  });

  test('World Info opens, and comes back out the same', () {
    final file = {
      'entries': {
        '0': {
          'uid': 0,
          'key': ['harbor'],
          'keysecondary': ['fire'],
          'comment': 'Harbor',
          'content': 'The harbor burned down.',
          'constant': false,
          'selective': true,
          'selectiveLogic': 0,
          'order': 7,
          'disable': false,
          'depth': 4,
        },
        '1': {
          'key': ['dog'],
          'content': 'A dog.',
          'disable': true,
        },
      },
    };
    final book = LoreBook.read(file, name: 'World')!;
    expect(book.name, 'World');
    expect(book.entries, hasLength(2));
    final entry = book.usable.single;
    expect((entry.name, entry.order), ('Harbor', 7));
    expect(entry.comesUpIn('the harbor'), isFalse);
    expect(entry.comesUpIn('fire at the harbor'), isTrue);
    final out = book.toWorldInfo()['entries']! as Map<String, Object?>;
    expect(out['0'], (file['entries']!)['0']);
    expect(LoreBook.read({'spec': 'x'}), isNull);
    expect(
      LoreBook.read({
        'spec': 'lorebook_v3',
        'data': {
          'name': 'Mine',
          'entries': [
            {
              'keys': ['a'],
              'content': 'b',
            },
          ],
        },
      })!.usable,
      hasLength(1),
    );
  });

  test('other lorebooks are told too, and cannot loosen the lock', () async {
    LoreEntry always(String text) =>
        LoreEntry(name: 'x', content: text, always: true);
    Future<ChatSession> open(CharacterCard who, List<LoreEntry> lore) async {
      final server = await FakeServer.start();
      final store = StoryStore.inMemory();
      final chat = ChatSession(
        store: store,
        chatId: store.startChat(store.addCharacter(who)),
        card: who,
        connection: () =>
            ModelConnection(address: server.address, model: 'tiny'),
        persona: () => const Persona(name: 'Sam'),
        lore: () => lore,
      );
      addTearDown(() async {
        chat.close();
        store.close();
        await server.close();
      });
      chat.send(const [MessagePart(PartKind.speech, 'Hello')]);
      while (chat.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      return chat;
    }

    final free = await open(card(), [always('It is winter.')]);
    expect(free.usedLore.single.content, 'It is winter.');
    expect(free.locked, isFalse);
    final minor = await open(card(), [always('{{char}} is 15 years old.')]);
    expect(minor.locked, isTrue);
    expect(
      (await open(card(), [always('A boy of 12 lives here.')])).locked,
      isFalse,
    );
    final unclear = CharacterCard.write(name: 'Kim', description: 'A baker.');
    final kept = await open(unclear, [always('Kim loves to kiss.')]);
    expect(kept.usedLore, isEmpty);
  });

  test('a lorebook is used with who it is for', () {
    final store = StoryStore.inMemory();
    addTearDown(store.close);
    final ana = store.addCharacter(card());
    final id = store.addLorebook(const LoreBook(name: 'World'), everyone: true);
    expect(store.lorebooks().single.everyone, isTrue);
    store.useLorebook(id, everyone: false, characters: {ana});
    expect(store.lorebooks().single.characters, {ana});
    store.deleteCharacter(ana);
    expect(store.lorebooks().single.characters, isEmpty);
    store.deleteLorebook(id);
    expect(store.lorebooks(), isEmpty);
  });

  test('reasoning is told apart from the reply', () {
    expect(reasoningIn('<think>a b'), 'a b');
    expect(reasoningIn('<think>a b</think>c'), 'a b');
    expect(reasoningIn('a b</think>c'), 'a b');
    expect(reasoningIn('Hello'), '');
  });
}
