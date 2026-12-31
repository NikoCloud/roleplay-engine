import 'dart:convert';

import 'package:engine/engine.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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

  String get userName => store.setting('user_name') ?? '';
  set userName(String value) => store.setSetting('user_name', value.trim());

  CharacterCard card(int id) => _cards[id] ??= store.character(id);

  int addCharacter(CharacterCard card) {
    final id = store.addCharacter(card);
    notifyListeners();
    return id;
  }

  void deleteCharacter(int id) {
    store.deleteCharacter(id);
    _cards.remove(id);
    notifyListeners();
  }

  int startChat(int characterId) {
    final id = store.startChat(
      characterId,
      greeting: card(characterId).firstMessage,
    );
    notifyListeners();
    return id;
  }

  void deleteChat(int id) {
    store.deleteChat(id);
    notifyListeners();
  }

  void chatChanged() => notifyListeners();
}

/// Gives every screen the [AppModel], and redraws it when that changes.
class AppScope extends InheritedNotifier<AppModel> {
  const AppScope({required AppModel model, required super.child, super.key})
    : super(notifier: model);

  static AppModel of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
