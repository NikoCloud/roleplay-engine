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

  test('reasoning is told apart from the reply', () {
    expect(reasoningIn('<think>a b'), 'a b');
    expect(reasoningIn('<think>a b</think>c'), 'a b');
    expect(reasoningIn('a b</think>c'), 'a b');
    expect(reasoningIn('Hello'), '');
  });
}
