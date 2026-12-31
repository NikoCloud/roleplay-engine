import 'dart:convert';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'card.dart';
import 'facts.dart';
import 'message_part.dart';
import 'traits.dart';

typedef CharacterInfo = ({int id, String name});
typedef ChatInfo = ({
  int id,
  int characterId,
  String name,
  String title,
  bool pinned,
  String preview,
});

/// One message. A character's message keeps every version that was written.
class Message {
  Message.user(this.parts, {this.id = 0})
    : fromUser = true,
      versions = const [],
      active = 0;

  Message.character(this.versions, {this.active = 0, this.id = 0})
    : fromUser = false,
      parts = const [];

  factory Message._load(int id, String body) {
    final json = jsonDecode(body) as Map<String, Object?>;
    if (json['parts'] case final List<Object?> parts) {
      return Message.user([
        for (final part in parts)
          MessagePart.fromJson(part! as Map<String, Object?>),
      ], id: id);
    }
    return Message.character(
      (json['versions']! as List).cast<String>(),
      active: json['active']! as int,
      id: id,
    );
  }

  final int id;
  final bool fromUser;
  final List<MessagePart> parts;
  final List<String> versions;
  final int active;

  String get reply => versions[active];

  String get plainText =>
      fromUser ? parts.map((part) => part.text).join(' ') : reply;

  String get _body => jsonEncode(
    fromUser ? {'parts': parts} : {'versions': versions, 'active': active},
  );
}

enum JobStatus { done, failed, stopped }

/// What the engine did for one reply, and what came of it.
class JobRecord {
  const JobRecord({
    required this.messageId,
    required this.print,
    required this.name,
    required this.status,
    required this.took,
    this.sent = '',
    this.got = '',
    this.changes = const {},
  });

  final int messageId;

  /// Which wording of the message this was about. After an edit or a reroll
  /// it no longer matches, and after an undo it does again.
  final String print;
  final String name;
  final JobStatus status;
  final Duration took;

  /// What the model was given, and what it answered.
  final String sent;
  final String got;
  final Facts changes;
}

/// The story file: every character, chat and message, and what changed when.
class StoryStore {
  StoryStore.open(String path) : this._(sqlite3.open(path));
  StoryStore.inMemory() : this._(sqlite3.openInMemory());

  StoryStore._(this._db) {
    _db.execute('PRAGMA foreign_keys = ON');
    final version = _db.userVersion;
    if (version > _upgrades.length) {
      throw StateError('This story file was made by a newer version.');
    }
    for (var next = version; next < _upgrades.length; next++) {
      _together(() {
        _db.execute(_upgrades[next]);
        _db.userVersion = next + 1;
      });
    }
  }

  /// Each one takes the file up a version. Never change one that shipped.
  static const _upgrades = [
    '''
    CREATE TABLE settings(name TEXT PRIMARY KEY, value TEXT NOT NULL);
    CREATE TABLE characters(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL, card TEXT NOT NULL, art BLOB);
    CREATE TABLE chats(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      character_id INTEGER NOT NULL
        REFERENCES characters(id) ON DELETE CASCADE,
      used INTEGER NOT NULL);
    CREATE TABLE messages(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
      body TEXT NOT NULL);
    CREATE INDEX messages_chat ON messages(chat_id, id);
    CREATE TABLE changes(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
      turn INTEGER NOT NULL, message_id INTEGER NOT NULL,
      before TEXT, after TEXT);
    CREATE INDEX changes_turn ON changes(chat_id, turn);
    ''',
    '''
    ALTER TABLE chats ADD COLUMN title TEXT NOT NULL DEFAULT '';
    ALTER TABLE chats ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE chats ADD COLUMN note TEXT NOT NULL DEFAULT '';
    ''',
    '''
    ALTER TABLE characters ADD COLUMN profile TEXT NOT NULL DEFAULT '{}';
    CREATE TABLE jobs(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
      message_id INTEGER NOT NULL, print TEXT NOT NULL,
      name TEXT NOT NULL, status TEXT NOT NULL, ms INTEGER NOT NULL,
      sent TEXT NOT NULL, got TEXT NOT NULL, changes TEXT NOT NULL);
    CREATE INDEX jobs_chat ON jobs(chat_id, id);
    ''',
  ];

  final Database _db;

  void close() => _db.close();

  void _together(void Function() work) {
    _db.execute('BEGIN');
    try {
      work();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  // Settings. Keys and passwords don't belong here.

  String? setting(String name) {
    final rows = _db.select('SELECT value FROM settings WHERE name = ?', [
      name,
    ]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  void setSetting(String name, String value) => _db.execute(
    'INSERT OR REPLACE INTO settings(name, value) VALUES(?, ?)',
    [name, value],
  );

  // Characters.

  int addCharacter(CharacterCard card) {
    _db.execute('INSERT INTO characters(name, card, art) VALUES(?, ?, ?)', [
      card.name,
      card.raw,
      card.art,
    ]);
    return _db.lastInsertRowId;
  }

  List<CharacterInfo> characters() => [
    for (final row in _db.select(
      'SELECT id, name FROM characters ORDER BY name COLLATE NOCASE, id',
    ))
      (id: row['id'] as int, name: row['name'] as String),
  ];

  CharacterCard character(int id) {
    final row = _db.select('SELECT card, art FROM characters WHERE id = ?', [
      id,
    ]).single;
    return CharacterCard.fromJson(
      row['card'] as String,
      art: row['art'] as Uint8List?,
    );
  }

  Profile profile(int id) => Profile.fromJson(
    jsonDecode(
          _db.select('SELECT profile FROM characters WHERE id = ?', [
                id,
              ]).single['profile']
              as String,
        )
        as Map<String, Object?>,
  );

  void setProfile(int id, Profile profile) => _db.execute(
    'UPDATE characters SET profile = ? WHERE id = ?',
    [jsonEncode(profile.toJson()), id],
  );

  void changeCharacter(int id, CharacterCard card) => _db.execute(
    'UPDATE characters SET name = ?, card = ?, art = ? WHERE id = ?',
    [card.name, card.raw, card.art, id],
  );

  void deleteCharacter(int id) =>
      _db.execute('DELETE FROM characters WHERE id = ?', [id]);

  // Chats.

  /// Starts with the first of [greetings], and the rest as other versions.
  int startChat(int characterId, {List<String> greetings = const []}) {
    late int id;
    _together(() {
      _db.execute('INSERT INTO chats(character_id, used) VALUES(?, ?)', [
        characterId,
        _nextUse(),
      ]);
      id = _db.lastInsertRowId;
      // Not logged as a change, so undo can't remove the opening.
      if (greetings.isNotEmpty) {
        _db.execute('INSERT INTO messages(chat_id, body) VALUES(?, ?)', [
          id,
          Message.character(greetings)._body,
        ]);
      }
    });
    return id;
  }

  /// Counts up instead of using the clock, which can jump.
  int _nextUse() =>
      _db
              .select('SELECT coalesce(max(used), 0) + 1 AS n FROM chats')
              .single['n']
          as int;

  List<ChatInfo> chats() => [
    for (final row in _db.select('''
      SELECT chats.id, character_id, name, title, pinned,
        (SELECT body FROM messages WHERE chat_id = chats.id
          ORDER BY id DESC LIMIT 1) AS last
      FROM chats JOIN characters ON characters.id = character_id
      ORDER BY pinned DESC, used DESC'''))
      (
        id: row['id'] as int,
        characterId: row['character_id'] as int,
        name: row['name'] as String,
        title: row['title'] as String,
        pinned: row['pinned'] == 1,
        preview: switch (row['last']) {
          final String body => Message._load(0, body).plainText,
          _ => '',
        },
      ),
  ];

  /// Copies a chat, or only the part up to the message [upTo].
  int copyChat(int id, {int? upTo}) {
    late int copy;
    _together(() {
      _db.execute(
        'INSERT INTO chats(character_id, used, title, note) '
        'SELECT character_id, ?, title, note FROM chats WHERE id = ?',
        [_nextUse(), id],
      );
      copy = _db.lastInsertRowId;
      _db.execute(
        'INSERT INTO messages(chat_id, body) SELECT ?, body FROM messages '
        'WHERE chat_id = ? AND (? IS NULL OR id <= ?) ORDER BY id',
        [copy, id, upTo, upTo],
      );
      List<int> ids(int chat) => [
        for (final row in _db.select(
          'SELECT id FROM messages WHERE chat_id = ? ORDER BY id',
          [chat],
        ))
          row['id'] as int,
      ];
      final from = ids(id);
      for (final (index, to) in ids(copy).indexed) {
        _db.execute(
          'INSERT INTO jobs(chat_id, message_id, print, name, status, ms, '
          'sent, got, changes) SELECT ?, ?, print, name, status, ms, sent, '
          'got, changes FROM jobs WHERE chat_id = ? AND message_id = ? '
          'ORDER BY id',
          [copy, to, id, from[index]],
        );
      }
    });
    return copy;
  }

  void renameChat(int id, String title) => _db.execute(
    'UPDATE chats SET title = ? WHERE id = ?',
    [title.trim(), id],
  );

  void pinChat(int id, {required bool pinned}) => _db.execute(
    'UPDATE chats SET pinned = ? WHERE id = ?',
    [pinned ? 1 : 0, id],
  );

  /// Something the model is always told in this chat.
  String chatNote(int id) =>
      _db.select('SELECT note FROM chats WHERE id = ?', [id]).single['note']
          as String;

  void setChatNote(int id, String note) =>
      _db.execute('UPDATE chats SET note = ? WHERE id = ?', [note, id]);

  void deleteChat(int id) =>
      _db.execute('DELETE FROM chats WHERE id = ?', [id]);

  // Jobs: what was worked out around each reply.

  void addJob(int chatId, JobRecord job) {
    _db.execute(
      'INSERT INTO jobs(chat_id, message_id, print, name, status, ms, sent, '
      'got, changes) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        chatId,
        job.messageId,
        job.print,
        job.name,
        job.status.name,
        job.took.inMilliseconds,
        job.sent,
        job.got,
        jsonEncode(job.changes),
      ],
    );
    // The full text is only for looking into recent turns.
    _db.execute(
      "UPDATE jobs SET sent = '', got = '' WHERE id = (SELECT id FROM jobs "
      'WHERE chat_id = ? ORDER BY id DESC LIMIT 1 OFFSET 150)',
      [chatId],
    );
  }

  /// Oldest first.
  List<JobRecord> jobs(int chatId) => [
    for (final row in _db.select(
      'SELECT * FROM jobs WHERE chat_id = ? ORDER BY id',
      [chatId],
    ))
      JobRecord(
        messageId: row['message_id'] as int,
        print: row['print'] as String,
        name: row['name'] as String,
        status: JobStatus.values.byName(row['status'] as String),
        took: Duration(milliseconds: row['ms'] as int),
        sent: row['sent'] as String,
        got: row['got'] as String,
        changes: (jsonDecode(row['changes'] as String) as Map<String, Object?>)
            .cast<String, String>(),
      ),
  ];

  // Messages. Every change is logged with its turn, so it can be undone.

  List<Message> messages(int chatId) => [
    for (final row in _db.select(
      'SELECT id, body FROM messages WHERE chat_id = ? ORDER BY id',
      [chatId],
    ))
      Message._load(row['id'] as int, row['body'] as String),
  ];

  int nextTurn(int chatId) =>
      _db.select(
            'SELECT coalesce(max(turn), 0) + 1 AS n FROM changes '
            'WHERE chat_id = ?',
            [chatId],
          ).single['n']
          as int;

  Message addMessage(int chatId, int turn, Message message) {
    late int id;
    _together(() {
      _db.execute('INSERT INTO messages(chat_id, body) VALUES(?, ?)', [
        chatId,
        message._body,
      ]);
      id = _db.lastInsertRowId;
      _log(chatId, turn, id, null, message._body);
    });
    return Message._load(id, message._body);
  }

  /// Saves [message] over the one with the same id.
  void changeMessage(int chatId, int turn, Message message) => _together(() {
    _log(chatId, turn, message.id, _bodyOf(message.id), message._body);
    _db.execute('UPDATE messages SET body = ? WHERE id = ?', [
      message._body,
      message.id,
    ]);
  });

  void deleteMessage(int chatId, int turn, int id) => _together(() {
    _log(chatId, turn, id, _bodyOf(id), null);
    _db.execute('DELETE FROM messages WHERE id = ?', [id]);
  });

  bool canUndo(int chatId) => nextTurn(chatId) > 1;

  /// Puts back everything the last turn changed.
  void undo(int chatId) => _together(() {
    final turn = nextTurn(chatId) - 1;
    for (final row in _db.select(
      'SELECT message_id, before FROM changes '
      'WHERE chat_id = ? AND turn = ? ORDER BY id DESC',
      [chatId, turn],
    )) {
      final id = row['message_id'] as int;
      final before = row['before'] as String?;
      if (before == null) {
        _db.execute('DELETE FROM messages WHERE id = ?', [id]);
      } else {
        _db.execute(
          'INSERT OR REPLACE INTO messages(id, chat_id, body) VALUES(?, ?, ?)',
          [id, chatId, before],
        );
      }
    }
    _db.execute('DELETE FROM changes WHERE chat_id = ? AND turn = ?', [
      chatId,
      turn,
    ]);
  });

  String _bodyOf(int id) =>
      _db.select('SELECT body FROM messages WHERE id = ?', [id]).single['body']
          as String;

  void _log(int chatId, int turn, int id, String? before, String? after) {
    _db.execute(
      'INSERT INTO changes(chat_id, turn, message_id, before, after) '
      'VALUES(?, ?, ?, ?, ?)',
      [chatId, turn, id, before, after],
    );
    _db.execute('UPDATE chats SET used = ? WHERE id = ?', [_nextUse(), chatId]);
  }
}
