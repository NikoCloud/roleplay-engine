import 'dart:convert';
import 'dart:typed_data';

import 'package:engine/engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'look.dart';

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
  final ModelClient client;
  final ServerFinder finder;
  final _cards = <int, CharacterCard>{};
  final _colors = <int, ColorScheme>{};

  ModelConnection? connection;

  Future<void> load() async {
    try {
      final saved = await _vault.read();
      if (saved == null) return;
      final json = jsonDecode(saved) as Map<String, Object?>;
      connection = ModelConnection(
        address: Uri.parse(json['address']! as String),
        model: json['model']! as String,
        key: json['key']! as String,
      );
    } catch (_) {
      // Storage the system can't open any more. The user connects again.
      connection = null;
    }
  }

  Future<void> connect(ModelConnection? value) async {
    await _vault.write(
      value == null
          ? null
          : jsonEncode({
              'address': '${value.address}',
              'model': value.model,
              'key': value.key,
            }),
    );
    connection = value;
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

  late ReplySettings _replies = () {
    final json = _saved('replies');
    return ReplySettings(
      temperature: (json['temperature'] as num?)?.toDouble(),
      maxTokens: json['maxTokens'] as int?,
      contextTokens: (json['contextTokens'] as int?) ?? 12000,
    );
  }();
  ReplySettings get replies => _replies;
  set replies(ReplySettings value) {
    _replies = value;
    store.setSetting(
      'replies',
      jsonEncode({
        'temperature': value.temperature,
        'maxTokens': value.maxTokens,
        'contextTokens': value.contextTokens,
      }),
    );
    notifyListeners();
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
    super.dispose();
  }

  CharacterCard card(int id) => _cards[id] ??= store.character(id);

  int addCharacter(CharacterCard card) {
    final id = store.addCharacter(card);
    notifyListeners();
    return id;
  }

  void changeCharacter(int id, CharacterCard card) {
    store.changeCharacter(id, card);
    _cards.remove(id);
    _colors.remove(id);
    notifyListeners();
  }

  void deleteCharacter(int id) {
    store.deleteCharacter(id);
    _cards.remove(id);
    _colors.remove(id);
    notifyListeners();
  }

  int startChat(int characterId) {
    final id = store.startChat(
      characterId,
      greetings: card(characterId).greetings,
    );
    notifyListeners();
    return id;
  }

  void deleteChat(int id) {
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
