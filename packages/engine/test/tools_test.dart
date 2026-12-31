import 'dart:convert';

import 'package:engine/engine.dart';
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

void main() {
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
