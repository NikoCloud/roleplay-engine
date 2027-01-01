import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'attachment.dart';
import 'card.dart';
import 'chat_session.dart';
import 'facts.dart';
import 'lorebook.dart';
import 'macros.dart';
import 'message_part.dart';
import 'moments.dart';
import 'save_file.dart';
import 'text_kinds.dart';
import 'traits.dart';

/// A backup that can't be used, with a reason a person can read.
class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What a backup holds, and what had to be left out of it.
typedef BackupReport = ({
  int characters,
  int chats,
  List<String> leftOut,

  /// What the app wrote into it when it was made.
  String? note,
});

/// How much room each kind of thing takes, in bytes.
typedef StorySizes = ({
  int everything,
  int art,
  int files,
  int saves,
  int logs,
  int undo,
});

/// Numbers about one chat, or about everything.
typedef StoryStats = ({
  int mine,
  int replies,
  int versions,
  int myWords,
  int theirWords,
  int longest,
  Duration writing,
});

typedef CharacterInfo = ({int id, String name});

/// A point in a story that never changes.
typedef SaveInfo = ({
  int id,
  int characterId,
  String name,
  DateTime made,
  int opening,

  /// Zero when only the memories came along, without the conversation.
  int messages,
  String preview,
});
typedef LoreBookInfo = ({
  int id,
  LoreBook book,
  bool everyone,
  Set<int> characters,
});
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
  Message.user(this.parts, {this.files = const [], this.id = 0})
    : fromUser = true,
      versions = const [],
      active = 0;

  Message.character(this.versions, {this.active = 0, this.id = 0})
    : fromUser = false,
      files = const [],
      parts = const [];

  factory Message._load(int id, String body) =>
      Message.fromJson(jsonDecode(body) as Map<String, Object?>, id: id);

  factory Message.fromJson(Map<String, Object?> json, {int id = 0}) {
    if (json['parts'] case final List<Object?> parts) {
      return Message.user(
        [
          for (final part in parts)
            MessagePart.fromJson(part! as Map<String, Object?>),
        ],
        files: [
          if (json['files'] case final List<Object?> files)
            for (final file in files)
              Attachment.fromJson(file! as Map<String, Object?>),
        ],
        id: id,
      );
    }
    final versions = [...(json['versions']! as List).cast<String>()];
    return Message.character(
      versions,
      active: RangeError.checkValidIndex(json['active']! as int, versions),
      id: id,
    );
  }

  final int id;
  final bool fromUser;
  final List<MessagePart> parts;

  /// The pictures and documents the user sent with it.
  final List<Attachment> files;
  final List<String> versions;
  final int active;

  String get reply => versions[active];

  String get plainText => fromUser
      ? [
          for (final file in files) file.mention,
          for (final part in parts) part.text,
        ].join(' ')
      : reply;

  Map<String, Object?> toJson() => fromUser
      ? {
          'parts': [for (final part in parts) part.toJson()],
          if (files.isNotEmpty)
            'files': [for (final file in files) file.toJson()],
        }
      : {'versions': versions, 'active': active};

  String get _body => jsonEncode(toJson());
}

/// What the last turn did to a chat, which is what an undo takes back.
enum LastChange { sent, reply, reroll, longer, version, edit, format, delete }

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
    this.thinking = '',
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

  /// What the model thought first. It's only here to be looked at, and no
  /// model is ever sent it.
  final String thinking;
}

/// The story file: every character, chat and message, and what changed when.
class StoryStore {
  StoryStore.open(String path) : this._(sqlite3.open(path), path);
  StoryStore.inMemory() : this._(sqlite3.openInMemory(), null);

  StoryStore._(this._db, this.path) {
    try {
      _upgrade();
    } catch (_) {
      _db.close();
      rethrow;
    }
  }

  void _upgrade() {
    _db.execute('PRAGMA foreign_keys = ON');
    final version = _db.userVersion;
    if (version > _upgrades.length) {
      throw StateError('This story file was made by a newer version.');
    }
    for (var next = version; next < _upgrades.length; next++) {
      _together(() {
        _db.execute(_upgrades[next]);
        if (next == 4) _keepRemembered();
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
    '''
    ALTER TABLE chats ADD COLUMN remembers INTEGER;
    CREATE TABLE moments(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
      message_id INTEGER, print TEXT NOT NULL, text TEXT NOT NULL);
    CREATE INDEX moments_chat ON moments(chat_id, id);
    ''',
    '''
    ALTER TABLE moments ADD COLUMN origin TEXT;
    CREATE TABLE saves(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      character_id INTEGER NOT NULL
        REFERENCES characters(id) ON DELETE CASCADE,
      content_id TEXT NOT NULL,
      name TEXT NOT NULL, made INTEGER NOT NULL, opening INTEGER NOT NULL,
      messages INTEGER NOT NULL, preview TEXT NOT NULL, body TEXT NOT NULL,
      UNIQUE(character_id, content_id));
    CREATE INDEX saves_character ON saves(character_id, made);
    ''',
    '''
    ALTER TABLE chats ADD COLUMN settings TEXT NOT NULL DEFAULT '{}';
    ALTER TABLE jobs ADD COLUMN thinking TEXT NOT NULL DEFAULT '';
    CREATE TABLE lorebooks(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL, body TEXT NOT NULL, everyone INTEGER NOT NULL);
    CREATE TABLE lorebook_characters(
      lorebook_id INTEGER NOT NULL
        REFERENCES lorebooks(id) ON DELETE CASCADE,
      character_id INTEGER NOT NULL
        REFERENCES characters(id) ON DELETE CASCADE,
      PRIMARY KEY(lorebook_id, character_id));
    CREATE TABLE files(
      id TEXT PRIMARY KEY, type TEXT NOT NULL, data BLOB NOT NULL);
    ''',
  ];

  /// In 0.5.0 a chat was linked to the one before it. Those chats keep what
  /// they remember, as their own copy.
  void _keepRemembered() {
    if (setting('remembers_earlier') != 'no') {
      final links = {
        for (final row in _db.select('SELECT id, remembers, title FROM chats'))
          row['id'] as int: (
            before: row['remembers'] as int?,
            title: row['title'] as String,
          ),
      };
      final brought = <int, List<Moment>>{};
      for (final id in links.keys) {
        final chain = <int>[];
        var next = links[id]!.before;
        while (next != null && next != id && !chain.contains(next)) {
          chain.add(next);
          next = links[next]?.before;
        }
        brought[id] = [
          for (final earlier in chain.reversed)
            for (final moment in momentsIn(messages(earlier), moments(earlier)))
              Moment(
                id: 0,
                chatId: id,
                text: moment.text,
                origin: switch (links[earlier]?.title) {
                  final String title when title.isNotEmpty => title,
                  _ => 'An earlier chat',
                },
              ),
        ];
      }
      brought.forEach(_addMoments);
    }
    _db.execute('UPDATE chats SET remembers = NULL');
  }

  final Database _db;

  /// Where the file is, or null when it's only in memory.
  final String? path;

  // Backups: the whole file, which is why they bring everything.

  static const _noteName = 'backup_note';

  /// Writes a copy of everything to a new file. A [note] goes along in it.
  void backUp(String path, {String? note}) {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
    _db.execute('VACUUM INTO ?', [path]);
    if (note == null) return;
    final copy = sqlite3.open(path);
    try {
      copy.execute(
        'INSERT OR REPLACE INTO settings(name, value) VALUES(?, ?)',
        [_noteName, note],
      );
    } finally {
      copy.close();
    }
  }

  /// Looks through the backup at [path] and makes it ready to be used in
  /// place of this file. It changes that file, so give it a copy.
  static BackupReport checkBackup(String path) {
    const damaged = BackupException(
      "This backup is damaged and can't be used.",
    );
    try {
      final file = sqlite3.open(path, mode: OpenMode.readOnly);
      try {
        // A backup only ever has tables. Anything that runs by itself was put
        // there by someone else.
        final odd = file.select(
          "SELECT 1 FROM sqlite_master WHERE type NOT IN ('table', 'index')",
        );
        if (file.userVersion < 1 || odd.isNotEmpty) {
          throw const BackupException("That isn't a backup of this app.");
        }
        if (file.userVersion > _upgrades.length) {
          throw const BackupException(
            'This backup was made by a newer version. Update the app first.',
          );
        }
        if (file.select('PRAGMA quick_check').first.values.first != 'ok') {
          throw damaged;
        }
      } finally {
        file.close();
      }
      final store = StoryStore.open(path);
      final fresh = StoryStore.inMemory();
      try {
        if (store._shape != fresh._shape) {
          throw const BackupException("That isn't a backup of this app.");
        }
        return store._tidyBackup();
      } finally {
        store.close();
        fresh.close();
      }
    } on SqliteException {
      throw const BackupException("That isn't a backup of this app.");
    } on BackupException {
      rethrow;
    } catch (_) {
      throw damaged;
    }
  }

  String get _shape => [
    for (final row in _db.select(
      "SELECT name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' "
      'ORDER BY name',
    ))
      '${row['name']} ${row['sql']}',
  ].join('\n');

  /// Removes what can't be read, and what the age lock doesn't allow.
  BackupReport _tidyBackup() {
    final leftOut = <String>[];
    if (_db.select('PRAGMA foreign_key_check').isNotEmpty) {
      throw const FormatException();
    }
    for (final (:id, :name) in characters()) {
      final CharacterCard who;
      try {
        who = character(id);
        profile(id);
      } catch (_) {
        leftOut.add("$name, whose card can't be read");
        deleteCharacter(id);
        continue;
      }
      final locked = who.ageStatus.locked;
      for (final save in saves(id)) {
        final fine = _readable(
          () => !locked || !saveFile(save.id).breaksLockOf(who),
        );
        if (fine) continue;
        leftOut.add('The save “${save.name}” with $name');
        deleteSave(save.id);
      }
    }
    for (final row in _db.select('SELECT id, character_id FROM chats')) {
      final id = row['id'] as int;
      final who = character(row['character_id'] as int);
      final fine = _readable(() {
        chatSettings(id);
        final all = _saveOf(id);
        return !who.ageStatus.locked || !all.breaksLockOf(who);
      });
      if (fine) continue;
      leftOut.add('A chat with ${who.name}');
      deleteChat(id);
    }
    lorebooks();
    final note = setting(_noteName);
    _db.execute('DELETE FROM settings WHERE name = ?', [_noteName]);
    return (
      characters: characters().length,
      chats: chats().length,
      leftOut: leftOut,
      note: note,
    );
  }

  static bool _readable(bool Function() check) {
    try {
      return check();
    } catch (_) {
      return false;
    }
  }

  // Room.

  StorySizes get sizes {
    int sum(String what, String table) =>
        _db
                .select('SELECT coalesce(sum($what), 0) AS n FROM $table')
                .single['n']
            as int;
    int pragma(String name) =>
        _db.select('PRAGMA $name').first.values.first! as int;
    return (
      everything: pragma('page_count') * pragma('page_size'),
      art: sum('length(art)', 'characters'),
      files: sum('length(data)', 'files'),
      saves: sum('length(body)', 'saves'),
      logs: sum('length(sent) + length(got) + length(thinking)', 'jobs'),
      undo: sum(
        "length(coalesce(before, '')) + length(coalesce(after, ''))",
        'changes',
      ),
    );
  }

  /// Forgets what models were sent and answered. What came of it stays.
  void clearLogs() => _db.execute(
    "UPDATE jobs SET sent = '', thinking = '', "
    "got = CASE WHEN name LIKE 'translation:%' THEN got ELSE '' END",
  );

  /// Forgets how to undo what was done until now.
  void clearUndo() => _db.execute('DELETE FROM changes');

  /// Removes pictures and documents that no message, save or undo has any
  /// more, and gives back the room of everything that was deleted.
  void shrink() {
    final used = <String>{};
    final id = RegExp('"id":"([0-9a-f]{64})"');
    for (final (what, table) in [
      ('body', 'messages'),
      ('body', 'saves'),
      ('before', 'changes'),
      ('after', 'changes'),
    ]) {
      for (final row in _db.select(
        'SELECT $what AS text FROM $table WHERE $what LIKE ?',
        ['%"files"%'],
      )) {
        for (final match in id.allMatches(row['text'] as String)) {
          used.add(match[1]!);
        }
      }
    }
    for (final row in _db.select('SELECT id FROM files')) {
      if (!used.contains(row['id'])) {
        _db.execute('DELETE FROM files WHERE id = ?', [row['id']]);
      }
    }
    _db.execute('VACUUM');
  }

  /// Numbers about one chat, one character's chats, or everything.
  StoryStats stats({int? chat, int? character}) {
    const which =
        'WHERE (?1 IS NULL OR chat_id = ?1) AND (?2 IS NULL OR chat_id IN '
        '(SELECT id FROM chats WHERE character_id = ?2))';
    var mine = 0, replies = 0, versions = 0;
    var myWords = 0, theirWords = 0, longest = 0;
    int words(String text) => RegExp(r'\S+').allMatches(text).length;
    for (final row in _db.select('SELECT id, body FROM messages $which', [
      chat,
      character,
    ])) {
      final message = Message._load(row['id'] as int, row['body'] as String);
      if (message.fromUser) {
        mine++;
        for (final part in message.parts) {
          myWords += words(part.text);
        }
      } else {
        final count = words(message.reply);
        replies++;
        versions += message.versions.length;
        theirWords += count;
        if (count > longest) longest = count;
      }
    }
    final ms = _db.select(
      "SELECT coalesce(sum(ms), 0) AS n FROM jobs $which AND name = 'reply'",
      [chat, character],
    ).single['n'];
    return (
      mine: mine,
      replies: replies,
      versions: versions,
      myWords: myWords,
      theirWords: theirWords,
      longest: longest,
      writing: Duration(milliseconds: ms as int),
    );
  }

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

  // Pictures and documents in messages.

  Attachment addFile(NewFile file) {
    final id = Attachment.idOf(file.bytes);
    _db.execute('INSERT OR IGNORE INTO files(id, type, data) VALUES(?, ?, ?)', [
      id,
      file.isPicture ? 'picture' : 'document',
      file.bytes,
    ]);
    return Attachment(
      id: id,
      name: file.name,
      isPicture: file.isPicture,
      size: file.bytes.length,
    );
  }

  /// Null when it was cleaned up.
  Uint8List? file(String id) =>
      _db.select('SELECT data FROM files WHERE id = ?', [
            id,
          ]).firstOrNull?['data']
          as Uint8List?;

  // Lorebooks that aren't part of a card.

  List<LoreBookInfo> lorebooks() {
    final users = <int, Set<int>>{};
    for (final row in _db.select('SELECT * FROM lorebook_characters')) {
      (users[row['lorebook_id'] as int] ??= {}).add(row['character_id'] as int);
    }
    return [
      for (final row in _db.select(
        'SELECT * FROM lorebooks ORDER BY name COLLATE NOCASE, id',
      ))
        (
          id: row['id'] as int,
          book: LoreBook.fromJson(
            jsonDecode(row['body'] as String) as Map<String, Object?>,
          ),
          everyone: row['everyone'] == 1,
          characters: users[row['id']] ?? const {},
        ),
    ];
  }

  int addLorebook(LoreBook book, {bool everyone = false}) {
    _db.execute('INSERT INTO lorebooks(name, body, everyone) VALUES(?, ?, ?)', [
      book.name,
      jsonEncode(book.toJson()),
      everyone ? 1 : 0,
    ]);
    return _db.lastInsertRowId;
  }

  void changeLorebook(int id, LoreBook book) => _db.execute(
    'UPDATE lorebooks SET name = ?, body = ? WHERE id = ?',
    [book.name, jsonEncode(book.toJson()), id],
  );

  /// Sets who the book is used with.
  void useLorebook(
    int id, {
    required bool everyone,
    Set<int> characters = const {},
  }) => _together(() {
    _db
      ..execute('UPDATE lorebooks SET everyone = ? WHERE id = ?', [
        everyone ? 1 : 0,
        id,
      ])
      ..execute('DELETE FROM lorebook_characters WHERE lorebook_id = ?', [id]);
    for (final character in characters) {
      _db.execute(
        'INSERT INTO lorebook_characters(lorebook_id, character_id) '
        'VALUES(?, ?)',
        [id, character],
      );
    }
  });

  void deleteLorebook(int id) =>
      _db.execute('DELETE FROM lorebooks WHERE id = ?', [id]);

  // Chats.

  /// Starts with the [opening] of [greetings], and the rest as other
  /// versions. The character remembers what's [brought] from a save.
  int startChat(
    int characterId, {
    List<String> greetings = const [],
    int opening = 0,
    List<Moment> brought = const [],
  }) {
    late int id;
    // Dice in an opening are thrown once, when its story starts.
    final openings = [for (final text in greetings) fillMacros(text)];
    _together(() {
      _db.execute('INSERT INTO chats(character_id, used) VALUES(?, ?)', [
        characterId,
        _nextUse(),
      ]);
      id = _db.lastInsertRowId;
      _addMoments(id, brought);
      // Not logged as a change, so undo can't remove the opening.
      if (greetings.isNotEmpty) {
        _db.execute('INSERT INTO messages(chat_id, body) VALUES(?, ?)', [
          id,
          Message.character(openings, active: opening)._body,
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

  /// A new chat with the same opening, note and settings. What the character
  /// brought along from a save comes too, and nothing that happened since.
  int startOver(int id, {required List<String> greetings}) {
    final first = messages(id).firstOrNull;
    final opening = first == null || first.fromUser ? 0 : first.active;
    final row = _db.select(
      'SELECT character_id, note, settings FROM chats WHERE id = ?',
      [id],
    ).single;
    final again = startChat(
      row['character_id'] as int,
      greetings: greetings,
      opening: opening < greetings.length ? opening : 0,
      brought: [
        for (final moment in moments(id))
          if (moment.messageId == null && moment.origin != null) moment,
      ],
    );
    _db.execute('UPDATE chats SET note = ?, settings = ? WHERE id = ?', [
      row['note'],
      row['settings'],
      again,
    ]);
    return again;
  }

  /// Puts sorted openings into the chats where nothing was said yet.
  void sortOpenings(int characterId, List<String> sorted) {
    String sortedOf(String version) {
      for (final text in sorted) {
        if (!madeFrom(text, version, plainly: true)) continue;
        // What was already rolled stays.
        return madeFrom(text, version) ? version : fillMacros(text);
      }
      return version;
    }

    String? better(String? body) {
      if (body == null) return null;
      final old = Message._load(0, body);
      return old.fromUser
          ? body
          : Message.character([
              for (final version in old.versions) sortedOf(version),
            ], active: old.active)._body;
    }

    _together(() {
      for (final row in _db.select(
        'SELECT id, chat_id, body FROM messages WHERE chat_id IN '
        '(SELECT id FROM chats WHERE character_id = ?) '
        'GROUP BY chat_id HAVING count(*) = 1',
        [characterId],
      )) {
        final body = better(row['body'] as String);
        if (body == row['body']) continue;
        _db.execute('UPDATE messages SET body = ? WHERE id = ?', [
          body,
          row['id'],
        ]);
        // Undoing a look at another opening shouldn't bring the old text.
        for (final change in _db.select(
          'SELECT id, before, after FROM changes '
          'WHERE chat_id = ? AND message_id = ?',
          [row['chat_id'], row['id']],
        )) {
          _db.execute('UPDATE changes SET before = ?, after = ? WHERE id = ?', [
            better(change['before'] as String?),
            better(change['after'] as String?),
            change['id'],
          ]);
        }
      }
    });
  }

  /// Copies a chat, or only the part up to the message [upTo].
  int copyChat(int id, {int? upTo}) {
    late int copy;
    _together(() {
      _db.execute(
        'INSERT INTO chats(character_id, used, title, note, settings) '
        'SELECT character_id, ?, title, note, settings FROM chats '
        'WHERE id = ?',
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
          'sent, got, changes, thinking) SELECT ?, ?, print, name, status, ms, '
          'sent, got, changes, thinking FROM jobs '
          'WHERE chat_id = ? AND message_id = ? '
          'ORDER BY id',
          [copy, to, id, from[index]],
        );
        _db.execute(
          'INSERT INTO moments(chat_id, message_id, print, text) '
          'SELECT ?, ?, print, text FROM moments '
          'WHERE chat_id = ? AND message_id = ? ORDER BY id',
          [copy, to, id, from[index]],
        );
      }
      _db.execute(
        'INSERT INTO moments(chat_id, print, text, origin) '
        'SELECT ?, print, text, origin FROM moments '
        'WHERE chat_id = ? AND message_id IS NULL ORDER BY id',
        [copy, id],
      );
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

  /// What this chat does its own way, such as which model it uses. Anything
  /// that isn't here follows the rest of the app.
  Map<String, Object?> chatSettings(int id) =>
      jsonDecode(
            _db.select('SELECT settings FROM chats WHERE id = ?', [
                  id,
                ]).single['settings']
                as String,
          )
          as Map<String, Object?>;

  /// Forgets the choice when [value] is null.
  void setChatSetting(int id, String name, Object? value) {
    final all = chatSettings(id)..[name] = value;
    _db.execute('UPDATE chats SET settings = ? WHERE id = ?', [
      jsonEncode(all..removeWhere((_, value) => value == null)),
      id,
    ]);
  }

  void deleteChat(int id) =>
      _db.execute('DELETE FROM chats WHERE id = ?', [id]);

  // Saves: points in a story to go back to, or to bring somewhere else.

  /// The latest first.
  List<SaveInfo> saves(int characterId) => [
    for (final row in _db.select(
      'SELECT id, name, made, opening, messages, preview FROM saves '
      'WHERE character_id = ? ORDER BY made DESC, id DESC',
      [characterId],
    ))
      (
        id: row['id'] as int,
        characterId: characterId,
        name: row['name'] as String,
        made: DateTime.fromMillisecondsSinceEpoch(row['made'] as int),
        opening: row['opening'] as int,
        messages: row['messages'] as int,
        preview: row['preview'] as String,
      ),
  ];

  /// Saves a chat as it is now, or as it was at the message [upTo].
  int addSave(int chatId, {int? upTo, DateTime? made}) {
    final save = _saveOf(chatId, upTo: upTo, made: made);
    return putSave(
      _db.select('SELECT character_id FROM chats WHERE id = ?', [
            chatId,
          ]).single['character_id']
          as int,
      save,
    );
  }

  SaveFile _saveOf(int chatId, {int? upTo, DateTime? made}) {
    final chat = _db.select(
      'SELECT character_id, title, note FROM chats WHERE id = ?',
      [chatId],
    ).single;
    final characterId = chat['character_id'] as int;
    final kept = [
      for (final message in messages(chatId))
        if (upTo == null || message.id <= upTo) message,
    ];
    final at = {
      for (final (index, message) in kept.indexed) message.id: index + 1,
    };
    return SaveFile(
      name: _freeName(characterId, chat['title'] as String),
      made: made ?? DateTime.now(),
      note: chat['note'] as String,
      messages: kept,
      jobs: [
        for (final job in jobs(chatId))
          if (SaveFile.keeps(job) && at.containsKey(job.messageId))
            JobRecord(
              messageId: at[job.messageId]!,
              print: job.print,
              name: job.name,
              status: job.status,
              took: Duration.zero,
              changes: job.changes,
            ),
      ],
      moments: [
        for (final moment in moments(chatId))
          if (moment.messageId == null || at.containsKey(moment.messageId))
            Moment(
              id: 0,
              chatId: 0,
              text: moment.text,
              messageId: at[moment.messageId],
              print: moment.print,
              origin: moment.origin,
            ),
      ],
      files: _filesIn(kept),
    );
  }

  /// The pictures and documents that go with [messages].
  List<NewFile> _filesIn(List<Message> messages) => [
    for (final used in {
      for (final message in messages)
        for (final file in message.files) file.id: file,
    }.values)
      if (file(used.id) case final bytes?)
        used.isPicture
            ? NewFile.picture(used.name, bytes)
            : NewFile.document(used.name, utf8.decode(bytes)),
  ];

  /// The chat's title or "Save", with a number once that's taken.
  String _freeName(int characterId, String title) {
    final taken = {for (final save in saves(characterId)) save.name};
    final base = title.isEmpty ? 'Save' : title;
    var name = title.isEmpty ? 'Save 1' : title;
    for (var next = 2; taken.contains(name); next++) {
      name = '$base $next';
    }
    return name;
  }

  /// Puts [save] with a character. The same one twice stays one.
  int putSave(int characterId, SaveFile save) {
    for (final file in save.files) {
      addFile(file);
    }
    final contentId = save.id;
    final same = _db.select(
      'SELECT id FROM saves WHERE character_id = ? AND content_id = ?',
      [characterId, contentId],
    ).firstOrNull;
    if (same != null) return same['id'] as int;
    final last = save.messages.lastOrNull?.plainText ?? '';
    _db.execute(
      'INSERT INTO saves(character_id, content_id, name, made, opening, messages, '
      'preview, body) VALUES(?, ?, ?, ?, ?, ?, ?, ?)',
      [
        characterId,
        contentId,
        save.name.isEmpty ? 'Save' : save.name,
        save.made.millisecondsSinceEpoch,
        save.opening,
        save.messages.length,
        last.length > 300 ? last.substring(0, 300) : last,
        jsonEncode(save.toJson()),
      ],
    );
    return _db.lastInsertRowId;
  }

  /// A save with its character, ready to be written to a file.
  SaveFile saveFile(int id) {
    final row = _db.select(
      'SELECT character_id, name, body FROM saves WHERE id = ?',
      [id],
    ).single;
    final save = SaveFile.fromJson(
      jsonDecode(row['body'] as String) as Map<String, Object?>,
    );
    final characterId = row['character_id'] as int;
    return SaveFile(
      name: row['name'] as String,
      made: save.made,
      note: save.note,
      messages: save.messages,
      jobs: save.jobs,
      moments: save.moments,
      card: character(characterId),
      sheet: profile(characterId),
      files: _filesIn(save.messages),
    );
  }

  /// A new chat that carries on from [save]. The save stays as it is.
  int startFromSave(int characterId, SaveFile save) {
    late int id;
    _together(() {
      _db.execute(
        'INSERT INTO chats(character_id, used, title, note) '
        'VALUES(?, ?, ?, ?)',
        [characterId, _nextUse(), save.name, save.note],
      );
      id = _db.lastInsertRowId;
      final ids = <int, int>{};
      for (final message in save.messages) {
        _db.execute('INSERT INTO messages(chat_id, body) VALUES(?, ?)', [
          id,
          message._body,
        ]);
        ids[message.id] = _db.lastInsertRowId;
      }
      for (final job in save.jobs) {
        _insertJob(id, ids[job.messageId]!, job);
      }
      _addMoments(id, [
        for (final moment in save.moments)
          Moment(
            id: 0,
            chatId: id,
            text: moment.text,
            messageId: ids[moment.messageId],
            print: moment.print,
            origin: moment.origin,
          ),
      ]);
    });
    return id;
  }

  void renameSave(int id, String name) =>
      _db.execute('UPDATE saves SET name = ? WHERE id = ?', [name.trim(), id]);

  void deleteSave(int id) =>
      _db.execute('DELETE FROM saves WHERE id = ?', [id]);

  // Moments: what a character still knows long after it happened.

  /// Every moment ever noted in a chat. See [momentsIn] for those that count.
  List<Moment> moments(int chatId) => [
    for (final row in _db.select(
      'SELECT * FROM moments WHERE chat_id = ? '
      'ORDER BY message_id IS NULL, message_id, id',
      [chatId],
    ))
      Moment(
        id: row['id'] as int,
        chatId: chatId,
        text: row['text'] as String,
        messageId: row['message_id'] as int?,
        print: row['print'] as String,
        origin: row['origin'] as String?,
      ),
  ];

  void _addMoments(int chatId, List<Moment> list) {
    for (final moment in list) {
      addMoment(
        chatId,
        moment.text,
        messageId: moment.messageId,
        print: moment.print,
        origin: moment.origin,
      );
    }
  }

  void addMoment(
    int chatId,
    String text, {
    int? messageId,
    String print = '',
    String? origin,
  }) => _db.execute(
    'INSERT INTO moments(chat_id, message_id, print, text, origin) '
    'VALUES(?, ?, ?, ?, ?)',
    [chatId, messageId, print, text, origin],
  );

  void changeMoment(int id, String text) =>
      _db.execute('UPDATE moments SET text = ? WHERE id = ?', [text, id]);

  void deleteMoment(int id) =>
      _db.execute('DELETE FROM moments WHERE id = ?', [id]);

  // Jobs: what was worked out around each reply.

  void addJob(int chatId, JobRecord job) {
    _insertJob(chatId, job.messageId, job);
    // The full text is only for looking into recent turns.
    _db.execute(
      "UPDATE jobs SET sent = '', got = '', thinking = '' WHERE id = (SELECT id FROM jobs "
      'WHERE chat_id = ? ORDER BY id DESC LIMIT 1 OFFSET 150)',
      [chatId],
    );
  }

  void _insertJob(int chatId, int messageId, JobRecord job) {
    _db.execute(
      'INSERT INTO jobs(chat_id, message_id, print, name, status, ms, sent, '
      'got, changes, thinking) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        chatId,
        messageId,
        job.print,
        job.name,
        job.status.name,
        job.took.inMilliseconds,
        job.sent,
        job.got,
        jsonEncode(job.changes),
        job.thinking,
      ],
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
        thinking: row['thinking'] as String,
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
  void changeMessage(int chatId, int turn, Message message) =>
      _together(() => _change(chatId, turn, message));

  void _change(int chatId, int turn, Message message) {
    _log(chatId, turn, message.id, _bodyOf(message.id), message._body);
    _db.execute('UPDATE messages SET body = ? WHERE id = ?', [
      message._body,
      message.id,
    ]);
  }

  /// Saves [sorted] messages, which have the same words as before. So whatever
  /// was learned from the old ones still counts, before and after an undo.
  void sortMessages(int chatId, int turn, List<Message> sorted) =>
      _together(() {
        final before = messages(chatId);
        for (final message in sorted) {
          _change(chatId, turn, message);
        }
        final after = messages(chatId);
        for (var at = 0; at < before.length; at++) {
          final old = printOf(before, at), now = printOf(after, at);
          if (old == now) continue;
          final where = [now, chatId, before[at].id, old];
          // A translation still has the old marks.
          _db
            ..execute(
              'INSERT INTO jobs(chat_id, message_id, print, name, status, ms, '
              'sent, got, changes, thinking) SELECT chat_id, message_id, ?, '
              'name, status, ms, sent, got, changes, thinking FROM jobs '
              'WHERE chat_id = ? AND message_id = ? AND print = ? '
              "AND name NOT LIKE '${ChatSession.translationJob}%' ORDER BY id",
              where,
            )
            ..execute(
              'INSERT INTO moments(chat_id, message_id, print, text, origin) '
              'SELECT chat_id, message_id, ?, text, origin FROM moments '
              'WHERE chat_id = ? AND message_id = ? AND print = ? ORDER BY id',
              where,
            );
        }
      });

  void deleteMessage(int chatId, int turn, int id) => _together(() {
    _log(chatId, turn, id, _bodyOf(id), null);
    _db.execute('DELETE FROM messages WHERE id = ?', [id]);
  });

  bool canUndo(int chatId) => nextTurn(chatId) > 1;

  /// What [undo] would take back, or null when there is nothing.
  LastChange? lastChange(int chatId) {
    final rows = _db.select(
      'SELECT message_id, before, after FROM changes '
      'WHERE chat_id = ? AND turn = ? ORDER BY id',
      [chatId, nextTurn(chatId) - 1],
    );
    if (rows.isEmpty) return null;
    final {'before': before as String?, 'after': after as String?} = rows.first;
    if (after == null) return LastChange.delete;
    final now = Message._load(0, after);
    if (before == null) {
      return now.fromUser ? LastChange.sent : LastChange.reply;
    }
    final old = Message._load(0, before);
    if (now.versions.length > old.versions.length) return LastChange.reroll;
    if (now.active != old.active) return LastChange.version;
    if (wordsOf(now.plainText) == wordsOf(old.plainText)) {
      return LastChange.format;
    }
    return !now.fromUser && now.reply.startsWith(old.reply)
        ? LastChange.longer
        : LastChange.edit;
  }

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
