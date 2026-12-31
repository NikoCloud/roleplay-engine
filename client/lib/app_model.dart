import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:engine/engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'chat_look.dart';
import 'languages.dart';
import 'look.dart';
import 'starters.dart';

/// Where the connection and its key are kept.
abstract interface class Vault {
  Future<String?> read();
  Future<void> write(String? value);
}

/// The system's own secure storage.
class SystemVault implements Vault {
  const SystemVault();
  static const _storage = FlutterSecureStorage();
  static const _name = 'model_connection';

  @override
  Future<String?> read() => _storage.read(key: _name);

  @override
  Future<void> write(String? value) => _storage.write(key: _name, value: value);
}

/// What the whole app shares: the stories and the connected model.
class AppModel extends ChangeNotifier {
  AppModel({
    required this.store,
    required Vault vault,
    ModelClient? client,
    ServerFinder? finder,
  }) : _vault = vault,
       client = client ?? ModelClient(),
       finder = finder ?? ServerFinder();

  final StoryStore store;
  final Vault _vault;

  /// Said once, on the first screen. It's how a restore reports.
  String? news;
  final ModelClient client;
  final ServerFinder finder;
  final _cards = <int, CharacterCard>{};
  final _colors = <int, ColorScheme>{};

  /// Every saved model. The keys are in here, so it only goes to the vault.
  List<ModelConnection> models = const [];
  String? _defaultModel;

  /// The model for everything that doesn't pick its own.
  ModelConnection? get connection =>
      models.where((model) => model.id == _defaultModel).firstOrNull ??
      models.firstOrNull;

  /// The model a chat uses, which is the default unless it picked one.
  ModelConnection? connectionFor(int chatId) {
    final picked = store.chatSettings(chatId)['model'];
    return models.where((model) => model.id == picked).firstOrNull ??
        connection;
  }

  Future<void> load() async {
    try {
      final saved = await _vault.read();
      if (saved == null) return;
      final json = jsonDecode(saved) as Map<String, Object?>;
      models = [
        // Until 0.6.0 there was only one, by itself.
        if (json['models'] case final List<Object?> list)
          for (final item in list)
            ModelConnection.fromJson(item! as Map<String, Object?>)
        else
          ModelConnection.fromJson({...json, 'id': 'first'}),
      ];
      _defaultModel = json['default'] as String?;
    } catch (_) {
      // Storage the system can't open any more. The user connects again.
      models = const [];
    }
  }

  Future<void> _saveModels(List<ModelConnection> list, String? using) async {
    await _vault.write(
      list.isEmpty
          ? null
          : jsonEncode({
              'models': [for (final model in list) model.toJson()],
              'default': using,
            }),
    );
    models = list;
    _defaultModel = using;
    notifyListeners();
  }

  /// Saves a model and uses it from now on. It takes the place of [change],
  /// or of the same one saved before.
  Future<void> connect(ModelConnection value, {ModelConnection? change}) {
    final old =
        change ??
        models
            .where(
              (model) =>
                  model.address == value.address && model.model == value.model,
            )
            .firstOrNull;
    final saved = ModelConnection(
      address: value.address,
      model: value.model,
      key: value.key,
      id: old?.id ?? newId(),
    );
    return _saveModels(
      old == null
          ? [...models, saved]
          : [for (final model in models) model.id == old.id ? saved : model],
      change == null ? saved.id : _defaultModel,
    );
  }

  Future<void> useModel(String id) => _saveModels(models, id);

  Future<void> removeModel(String id) => _saveModels([
    for (final model in models)
      if (model.id != id) model,
  ], _defaultModel);

  // Backups.

  /// Everything as one file, for the user to keep. The keys of models stay
  /// here, and only where the models are goes along.
  void backUp(String path) => store.backUp(
    path,
    note: jsonEncode([
      for (final model in models)
        {'address': '${model.address}', 'model': model.model, 'id': model.id},
    ]),
  );

  /// How everything was before the last restore, if there was one.
  File? get beforeRestore {
    final place = store.path;
    if (place == null) return null;
    final file = File('$place.before');
    return file.existsSync() ? file : null;
  }

  /// A new place for a backup to be checked in, next to the story file.
  String get incoming => '${store.path}.incoming';

  /// Puts the backup at [incoming] in place of everything. What's here now is
  /// kept as [beforeRestore]. This model can't be used after that, only the
  /// one it returns.
  Future<AppModel> restore() async {
    final place = store.path!;
    final report = StoryStore.checkBackup(incoming);
    await _tryOut(incoming);
    backUp('$place.now');
    dispose();
    store.close();
    var worked = false;
    try {
      await _move('$place.now', '$place.before');
      // One step, so there's a whole file at any moment.
      await _move(incoming, place);
      worked = true;
    } on FileSystemException {
      // The old file is still there.
    }
    final next = AppModel(
      store: StoryStore.open(place),
      vault: _vault,
      client: client,
      finder: finder,
    );
    await next.load();
    if (!worked) {
      return next..news = "The backup couldn't be put in place.";
    }
    await next._takeModels(report.note);
    return next
      ..news = [
        'Restored ${report.characters} '
            '${report.characters == 1 ? 'character' : 'characters'} and '
            '${report.chats} ${report.chats == 1 ? 'chat' : 'chats'}.',
        if (report.leftOut.isNotEmpty)
          'Left out:\n${report.leftOut.take(12).join('\n')}'
              '${report.leftOut.length > 12 ? '\nand more' : ''}',
      ].join('\n\n');
  }

  /// Virus scanners hold on to new files for a moment, so it tries again.
  static Future<void> _move(String from, String to) async {
    for (var left = 10; ; left--) {
      try {
        File(from).renameSync(to);
        return;
      } on FileSystemException {
        if (left == 0) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }

  /// Reads every setting of a backup once, so a broken one is found while
  /// there's still a way back.
  Future<void> _tryOut(String path) async {
    final other = StoryStore.open(path);
    try {
      final trial = AppModel(store: other, vault: _vault);
      final rules = [
        for (final rule in trial.rules)
          if (await rule.check() == null) rule,
      ];
      if (rules.length < trial.rules.length) trial.rules = rules;
      [
        trial.look,
        trial.replies,
        trial.presets,
        trial.preset,
        trial.themes,
        trial.theme,
        trial.quickButtons,
        trial.persona,
        trial.lorebooks,
      ].length;
      trial.dispose();
    } catch (_) {
      throw const BackupException("This backup is damaged and can't be used.");
    } finally {
      other.close();
    }
  }

  /// Adds the models of a backup that aren't here yet. Their keys have to be
  /// typed in again.
  Future<void> _takeModels(String? note) async {
    try {
      final list = [
        if (jsonDecode(note ?? '[]') case final List<Object?> list)
          for (final item in list)
            ModelConnection.fromJson(item! as Map<String, Object?>),
      ];
      final added = [
        for (final model in list)
          if (!models.any(
            (known) =>
                known.address == model.address && known.model == model.model,
          ))
            model,
      ];
      if (added.isEmpty) return;
      await _saveModels([...models, ...added], _defaultModel);
    } catch (_) {
      // Without them, the user connects again.
    }
  }

  /// Runs something on the story file, and redraws everything.
  void clean(void Function(StoryStore store) work) {
    work(store);
    store.shrink();
    notifyListeners();
  }

  /// Lets a chat do something its own way. Null goes back to the app's.
  void setChatSetting(int chatId, String name, Object? value) {
    store.setChatSetting(chatId, name, value);
    notifyListeners();
  }

  Map<String, Object?> _saved(String name) {
    try {
      return jsonDecode(store.setting(name) ?? '{}') as Map<String, Object?>;
    } on FormatException {
      return {};
    }
  }

  // Everything below is read once and written through.

  late LookSettings _look = LookSettings.fromJson(_saved('look'));
  LookSettings get look => _look;
  set look(LookSettings value) {
    _look = value;
    store.setSetting('look', jsonEncode(value.toJson()));
    notifyListeners();
  }

  late ReplySettings _replies = ReplySettings.fromJson(_saved('replies'));
  ReplySettings get replies => _replies;
  set replies(ReplySettings value) {
    _replies = value;
    store.setSetting('replies', jsonEncode(value.toJson()));
    notifyListeners();
  }

  List<T> _savedList<T>(
    String name,
    T Function(Map<String, Object?> json) read,
  ) => [
    if (_saved(name)['list'] case final List<Object?> list)
      for (final item in list.whereType<Map<String, Object?>>()) read(item),
  ];

  void _saveList(String name, List<Object?> list, {String? using}) {
    store.setSetting(name, jsonEncode({'list': list, 'using': using}));
    notifyListeners();
  }

  // Presets.

  late List<Preset> _presets = _savedList('presets', Preset.fromJson);
  late String? _preset = _saved('presets')['using'] as String?;
  List<Preset> get presets => _presets;

  /// The one for every chat that doesn't pick its own.
  Preset? get preset => _presetWith(_preset);

  Preset? _presetWith(Object? id) =>
      _presets.where((preset) => preset.id == id).firstOrNull;

  /// The preset a chat uses. It can also choose to use none.
  Preset? presetFor(int chatId) {
    final picked = store.chatSettings(chatId)['preset'];
    return picked == 'none' ? null : _presetWith(picked) ?? preset;
  }

  void _savePresets(List<Preset> list, String? using) {
    _presets = list;
    _preset = using;
    _saveList('presets', [
      for (final preset in list) preset.toJson(),
    ], using: using);
  }

  void usePreset(String? id) => _savePresets(_presets, id);

  /// Changes the one with the same id, or adds it.
  void savePreset(Preset preset, {bool isNew = false}) {
    final known = !isNew && _presetWith(preset.id) != null;
    _savePresets(
      known
          ? [for (final old in _presets) old.id == preset.id ? preset : old]
          : [
              ..._presets,
              Preset.fromJson({...preset.toJson(), 'id': newId()}),
            ],
      _preset,
    );
  }

  void deletePreset(String id) => _savePresets([
    for (final preset in _presets)
      if (preset.id != id) preset,
  ], _preset);

  /// The reply settings of a chat's preset, or the app's.
  ReplySettings repliesFor(int chatId) => presetFor(chatId)?.replies ?? replies;

  void changeReplies(int chatId, ReplySettings value) {
    final preset = presetFor(chatId);
    if (preset?.replies == null) {
      replies = value;
    } else {
      savePreset(
        Preset.fromJson({...preset!.toJson(), 'replies': value.toJson()}),
      );
    }
  }

  // How chats look.

  late List<ChatLook> _themes = _savedList('themes', ChatLook.fromJson);
  late String? _theme = _saved('themes')['using'] as String?;

  /// The user's own ones.
  List<ChatLook> get themes => _themes;

  ChatLook? _themeWith(Object? id) => [
    ...ChatLook.builtIn,
    ..._themes,
  ].where((look) => look.id == id).firstOrNull;

  ChatLook get theme => _themeWith(_theme) ?? ChatLook.builtIn.first;

  ChatLook themeFor(int chatId) =>
      _themeWith(store.chatSettings(chatId)['theme']) ?? theme;

  void _saveThemes(List<ChatLook> list, String? using) {
    _themes = list;
    _theme = using;
    _saveList('themes', [for (final look in list) look.toJson()], using: using);
  }

  void useTheme(String id) => _saveThemes(_themes, id);

  /// Changes the one with the same id, or adds it.
  void saveTheme(ChatLook look) => _saveThemes(
    _themes.any((old) => old.id == look.id)
        ? [for (final old in _themes) old.id == look.id ? look : old]
        : [..._themes, look.having('id', newId())],
    _theme,
  );

  void deleteTheme(String id) => _saveThemes([
    for (final look in _themes)
      if (look.id != id) look,
  ], _theme);

  /// What replies are translated into.
  String get language => store.setting('language') ?? deviceLanguage;
  set language(String value) {
    store.setSetting('language', value);
    notifyListeners();
  }

  // Text rules and quick buttons.

  late List<TextRule> _rules = _savedList('text_rules', TextRule.fromJson);
  List<TextRule> get rules => _rules;
  set rules(List<TextRule> value) {
    _rules = value;
    _saveList('text_rules', [for (final rule in value) rule.toJson()]);
  }

  late List<QuickButton> _quickButtons = _savedList(
    'quick_buttons',
    QuickButton.fromJson,
  );
  List<QuickButton> get quickButtons => _quickButtons;
  set quickButtons(List<QuickButton> value) {
    _quickButtons = value;
    _saveList('quick_buttons', [for (final button in value) button.toJson()]);
  }

  late List<Persona> _personas = () {
    final list = _saved('personas')['list'];
    return [
      if (list is List)
        for (final item in list.cast<Map<String, Object?>>())
          Persona(
            name: item['name']! as String,
            about: item['about']! as String,
          )
      else
        // 0.2.0 only had a name.
        Persona(name: store.setting('user_name') ?? ''),
    ];
  }();
  late int _persona = (_saved('personas')['using'] as int?) ?? 0;

  /// Whether to work out what changed after each reply.
  late bool _keepsTrack = store.setting('keeps_track') != 'no';
  bool get keepsTrack => _keepsTrack;
  set keepsTrack(bool value) {
    _keepsTrack = value;
    store.setSetting('keeps_track', value ? 'yes' : 'no');
    notifyListeners();
  }

  /// Whether new cards are read right away. Until the user decides, that's
  /// only for the user's own model, because a service may charge for it.
  bool get readsNewCards => switch (store.setting('reads_new_cards')) {
    'yes' => true,
    'no' => false,
    _ => connection != null && isPrivateHost(connection!.address.host),
  };
  set readsNewCards(bool value) {
    store.setSetting('reads_new_cards', value ? 'yes' : 'no');
    notifyListeners();
  }

  List<Persona> get personas => _personas;
  int get personaIndex => _persona;
  Persona get persona => _personas[_persona];

  void savePersonas(List<Persona> list, int using) {
    _personas = list;
    _persona = using.clamp(0, list.length - 1);
    store.setSetting(
      'personas',
      jsonEncode({
        'using': _persona,
        'list': [
          for (final persona in list)
            {'name': persona.name, 'about': persona.about},
        ],
      }),
    );
    notifyListeners();
  }

  /// The colors a character brings, or a stand-in until the art is read.
  ColorScheme colorsOf(int id) => _colors[id] ??= () {
    final art = card(id).art;
    if (art != null) _readColors(id, art);
    return ColorScheme.fromSeed(
      seedColor: plainColorOf(card(id).name),
      brightness: Brightness.dark,
    );
  }();

  Future<void> _readColors(int id, Uint8List art) async {
    try {
      final colors = await ColorScheme.fromImageProvider(
        provider: MemoryImage(art),
        brightness: Brightness.dark,
      );
      // The picture may have been changed or deleted meanwhile.
      if (_closed || _cards[id]?.art != art) return;
      _colors[id] = colors;
      notifyListeners();
    } catch (_) {
      // An unreadable picture keeps the stand-in.
    }
  }

  bool _closed = false;

  @override
  void dispose() {
    _closed = true;
    for (final chat in [..._finishing.keys]) {
      _stopFinishing(chat);
    }
    for (final id in [..._readers.keys]) {
      stopReading(id);
    }
    super.dispose();
  }

  // Lorebooks besides those on cards.

  late List<LoreBookInfo> _lorebooks = store.lorebooks();
  List<LoreBookInfo> get lorebooks => _lorebooks;

  final _lore = <int, List<LoreEntry>>{};

  /// The entries of every lorebook used with this character. It stays the same
  /// list until a book changes.
  List<LoreEntry> loreOf(int characterId) => _lore[characterId] ??= [
    for (final info in _lorebooks)
      if (info.everyone || info.characters.contains(characterId))
        ...info.book.usable,
  ];

  void _loreChanged() {
    _lore.clear();
    _lorebooks = store.lorebooks();
    notifyListeners();
  }

  /// Uses a new book with [character], or with everyone.
  void addLorebook(LoreBook book, {int? character}) {
    final id = store.addLorebook(book, everyone: character == null);
    if (character != null) {
      store.useLorebook(id, everyone: false, characters: {character});
    }
    _loreChanged();
  }

  void changeLorebook(int id, LoreBook book) {
    store.changeLorebook(id, book);
    _loreChanged();
  }

  void useLorebook(int id, {required bool everyone, required Set<int> who}) {
    store.useLorebook(id, everyone: everyone, characters: who);
    _loreChanged();
  }

  void deleteLorebook(int id) {
    store.deleteLorebook(id);
    _loreChanged();
  }

  CharacterCard card(int id) => _cards[id] ??= store.character(id);

  // Personality: what a model or the user worked out from the card.

  final _profiles = <int, Profile>{};
  final _readers = <int, CardImporter>{};
  final _readingProblems = <int, String>{};

  Profile profile(int id) => _profiles[id] ??= store.profile(id);

  bool isReading(int id) => _readers.containsKey(id);
  String? readingProblem(int id) => _readingProblems[id];

  void _saveProfile(int id, Profile profile) {
    final sorted = !identical(_profiles[id]?.openings, profile.openings);
    _profiles[id] = profile;
    store.setProfile(id, profile);
    if (sorted) store.sortOpenings(id, profile.greetingsOf(card(id)));
    notifyListeners();
  }

  /// Changes the profile by hand, also under a reader that's still going, so
  /// it can't write over the user's choice.
  void changeProfile(int id, Profile Function(Profile now) change) {
    if (_readers[id] case final reader?) {
      reader.profile = change(reader.profile);
    }
    _saveProfile(id, change(profile(id)));
  }

  /// Lets the model sort the card, or whatever part of it is still open.
  /// With an [opening], only the openings are sorted, that one first.
  Future<void> readCharacter(
    int id, {
    int? opening,
    ModelConnection? using,
  }) async {
    final model = using ?? connection;
    if (model == null || isReading(id)) return;
    final reader = _readers[id] = CardImporter(
      card: card(id),
      connection: model,
      client: client,
      profile: profile(id),
    );
    if (opening != null) reader.want(opening);
    _readingProblems.remove(id);
    notifyListeners();
    try {
      await reader.run(
        onlyOpenings: opening != null,
        // A service may charge for the others.
        onlyWanted: opening != null && !readsNewCards,
        onStep: () {
          if (_readers[id] == reader) _saveProfile(id, reader.profile);
        },
      );
    } on ModelException catch (error) {
      if (_readers[id] == reader) _readingProblems[id] = error.message;
    }
    if (_readers[id] != reader) return;
    _readers.remove(id);
    if (!_closed) notifyListeners();
  }

  /// The opening that has to be sorted before the chat with only this
  /// [message] can start, if any. The model would copy the way it's written.
  int? openingToSort(int id, Message message) {
    if (message.fromUser) return null;
    final sorted = profile(id).openings;
    final fits = [
      for (final (index, text) in card(id).greetings.indexed)
        if (madeFrom(text, message.reply, plainly: true)) index,
    ];
    if (fits.isEmpty || fits.any(sorted.containsKey)) return null;
    return fits.contains(message.active) ? message.active : fits.first;
  }

  /// Sorts an [opening] a chat is waiting for, before anything else.
  void wantOpening(int id, int opening, ModelConnection model) {
    if (_readers[id] case final reader?) {
      reader.want(opening);
    } else {
      unawaited(readCharacter(id, opening: opening, using: model));
    }
  }

  /// Reads cards that just came in, one after another.
  Future<void> readNewCards(List<int> ids) async {
    if (!readsNewCards) return;
    for (final id in ids) {
      if (_closed) return;
      // It may have been deleted while the others were read.
      if (!store.characters().any((info) => info.id == id)) continue;
      await readCharacter(id);
    }
  }

  void stopReading(int id) {
    _readers.remove(id)?.stop();
    if (!_closed) notifyListeners();
  }

  /// Adds a character, or gives the picture to one who came without it in a
  /// save file.
  int addCharacter(CharacterCard card) {
    if (card.art != null) {
      final id = _same(card);
      if (id != null && this.card(id).art == null) {
        changeCharacter(id, card);
        return id;
      }
    }
    final id = store.addCharacter(card);
    // The starter is already written the way chats are.
    if (identical(card, starter)) {
      store.setProfile(
        id,
        const Profile().withOpening(0, SortedOpening(card.greetings.first)),
      );
    }
    notifyListeners();
    return id;
  }

  /// Someone here with the same card, whatever their picture.
  int? _same(CharacterCard card) {
    for (final info in store.characters()) {
      if (info.name != card.name) continue;
      final other = this.card(info.id);
      if (other.story == card.story &&
          listEquals(other.greetings, card.greetings)) {
        return info.id;
      }
    }
    return null;
  }

  void changeCharacter(int id, CharacterCard card) {
    stopReading(id);
    final before = this.card(id).greetings;
    if (!listEquals(before, card.greetings)) {
      _saveProfile(id, profile(id).withOpenings(before, card.greetings));
    }
    store.changeCharacter(id, card);
    _cards.remove(id);
    _colors.remove(id);
    notifyListeners();
  }

  void deleteCharacter(int id) {
    for (final chat in store.chats()) {
      if (chat.characterId == id) _stopFinishing(chat.id);
    }
    stopReading(id);
    _profiles.remove(id);
    store.deleteCharacter(id);
    _cards.remove(id);
    _colors.remove(id);
    _loreChanged();
  }

  /// Starts a new scenario. The character remembers what happened in the save
  /// it comes [from], if there is one.
  int startChat(int characterId, {int opening = 0, int? from}) {
    final save = from == null ? null : store.saveFile(from);
    final id = store.startChat(
      characterId,
      greetings: profile(characterId).greetingsOf(card(characterId)),
      opening: opening,
      brought: save?.remembered ?? const [],
    );
    if (save != null) unawaited(_finishNotes(id, save));
    notifyListeners();
    return id;
  }

  /// The same story from its beginning. The old chat stays.
  int startOver(int chatId, int characterId) {
    final id = store.startOver(
      chatId,
      greetings: profile(characterId).greetingsOf(card(characterId)),
    );
    notifyListeners();
    return id;
  }

  /// A new chat from where a save left off. The save itself never changes.
  int carryOnFrom(int characterId, int save) {
    final id = store.startFromSave(characterId, store.saveFile(save));
    notifyListeners();
    return id;
  }

  /// Notes for saves made before the last reply was looked at, by the chat
  /// that needs them.
  final _finishing = <int, ChatSession>{};

  /// The end of a story matters most in the next one, so it isn't skipped.
  Future<void> _finishNotes(int chatId, SaveFile save) async {
    if (!keepsTrack || !save.messages.any((message) => message.fromUser)) {
      return;
    }
    // Played on a copy that's never kept.
    final aside = StoryStore.inMemory();
    final character = aside.addCharacter(save.card!);
    final chat = _finishing[chatId] = ChatSession(
      store: aside,
      chatId: aside.startFromSave(character, save),
      card: save.card!,
      connection: () => connection,
      persona: () => persona,
      profile: () => save.sheet,
      keepsTrack: () => true,
      client: client,
    );
    final known = {for (final moment in chat.moments) moment.text};
    await chat.finishNotes();
    if (_finishing[chatId] == chat) {
      _stopFinishing(chatId);
      for (final moment in chat.moments) {
        if (known.contains(moment.text)) continue;
        store.addMoment(chatId, moment.text, origin: save.name);
      }
      notifyListeners();
    }
    aside.close();
  }

  void _stopFinishing(int chatId) => _finishing.remove(chatId)?.close();

  // Saves.

  /// Saves a chat as it is, or as it was at the message [upTo].
  int saveChat(int chatId, {int? upTo}) {
    final id = store.addSave(chatId, upTo: upTo);
    notifyListeners();
    return id;
  }

  void renameSave(int id, String name) {
    store.renameSave(id, name);
    notifyListeners();
  }

  void deleteSave(int id) {
    store.deleteSave(id);
    notifyListeners();
  }

  /// Who a save from a file belongs to, or null when that isn't clear. Someone
  /// it was opened [near] comes first.
  int? characterFor(SaveFile save, {int? near}) {
    if (save.card case final card?) return _same(card);
    final name = save.characterName?.toLowerCase();
    final named = [
      for (final info in store.characters())
        if (info.name.toLowerCase() == name) info.id,
    ];
    return named.contains(near) ? near : named.singleOrNull;
  }

  /// Puts a save from a file with its character, who is added when they're
  /// not here yet. Returns who that is.
  int takeSave(SaveFile save, int? characterId) {
    final who = characterId == null ? save.card! : card(characterId);
    if ((who.ageStatus.locked || (save.card?.ageStatus.locked ?? false)) &&
        save.breaksLockOf(who)) {
      throw SaveException(
        "“${save.name}” can't be opened. It has romantic or sexual content, "
        "and the card doesn't clearly say ${who.name} is an adult.",
      );
    }
    final id = characterId ?? store.addCharacter(who);
    // A locked character's sheet is worked out here, never taken from a file.
    if (characterId == null && !who.ageStatus.locked) {
      store.setProfile(id, save.sheet);
    }
    store.putSave(id, save);
    notifyListeners();
    return id;
  }

  /// Changes [old], adds a moment, or removes it when [text] is empty.
  void changeMoment(int chatId, Moment? old, String text, {String? origin}) {
    if (old == null) {
      if (text.isNotEmpty) store.addMoment(chatId, text, origin: origin);
    } else if (text.isEmpty) {
      store.deleteMoment(old.id);
    } else {
      store.changeMoment(old.id, text);
    }
    notifyListeners();
  }

  void deleteChat(int id) {
    _stopFinishing(id);
    store.deleteChat(id);
    notifyListeners();
  }

  int copyChat(int id, {int? upTo}) {
    final copy = store.copyChat(id, upTo: upTo);
    notifyListeners();
    return copy;
  }

  void renameChat(int id, String title) {
    store.renameChat(id, title);
    notifyListeners();
  }

  void pinChat(int id, {required bool pinned}) {
    store.pinChat(id, pinned: pinned);
    notifyListeners();
  }

  void chatChanged() {
    if (!_closed) notifyListeners();
  }
}

/// One of the user's own buttons above the text box.
class QuickButton {
  const QuickButton({
    required this.name,
    required this.parts,
    this.sends = false,
  });

  factory QuickButton.fromJson(Map<String, Object?> json) => QuickButton(
    name: json['name']! as String,
    parts: [
      for (final part in json['parts']! as List<Object?>)
        MessagePart.fromJson(part! as Map<String, Object?>),
    ],
    sends: json['sends'] == true,
  );

  final String name;
  final List<MessagePart> parts;

  /// Whether it sends right away, instead of adding to the text box.
  final bool sends;

  Map<String, Object?> toJson() => {
    'name': name,
    'parts': [for (final part in parts) part.toJson()],
    'sends': sends,
  };
}

/// Tells things apart that have no number of their own.
String newId() {
  final random = Random();
  return [
    for (var i = 0; i < 4; i++) random.nextInt(1 << 16).toRadixString(36),
  ].join('-');
}

/// A calm color for someone without art, always the same for the same name.
Color plainColorOf(String name) => HSLColor.fromAHSL(
  1,
  name.codeUnits.fold(0, (sum, unit) => sum + unit * 7) % 360,
  0.32,
  0.3,
).toColor();

/// Gives every screen the [AppModel], and redraws it when that changes.
class AppScope extends InheritedNotifier<AppModel> {
  const AppScope({required AppModel model, required super.child, super.key})
    : super(notifier: model);

  static AppModel of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
