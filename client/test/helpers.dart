import 'dart:convert';

import 'package:engine/engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:roleplay_app/app.dart';
import 'package:roleplay_app/app_model.dart';

class MemoryVault implements Vault {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? value) async => this.value = value;
}

class NoServers extends ServerFinder {
  @override
  Future<List<FoundServer>> onThisDevice() async => [];
  @override
  Future<List<FoundServer>> onLocalNetwork() async => [];
}

class TestApp {
  TestApp() {
    model = AppModel(
      store: StoryStore.inMemory(),
      vault: vault,
      finder: NoServers(),
      client: ModelClient(newClient: () => MockClient.streaming(_answer)),
    );
    // Keeps the requests in each test to the ones it's about.
    model.readsNewCards = false;
  }

  final vault = MemoryVault();
  late final AppModel model;
  final prompts = <String>[];
  List<String> words = ['*She nods.* ', 'Tea?'];

  /// Answers some prompts differently. Null means [words].
  String? Function(String prompt)? answer;

  Future<http.StreamedResponse> _answer(
    http.BaseRequest request,
    http.ByteStream body,
  ) async {
    if (request.method == 'GET') {
      return http.StreamedResponse(
        Stream.value(utf8.encode('{"data":[{"id":"tiny"}]}')),
        200,
      );
    }
    final prompt = await body.bytesToString();
    prompts.add(prompt);
    final special = answer?.call(prompt);
    return http.StreamedResponse(() async* {
      for (final word in special == null ? words : [special]) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        yield utf8.encode(
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': word},
              },
            ],
          })}\n',
        );
      }
      yield utf8.encode('data: [DONE]\n');
    }(), 200);
  }

  Future<void> open(WidgetTester tester, Size size) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RoleplayApp(model: model));
  }

  Future<void> connect() => model.connect(
    ModelConnection(address: Uri.parse('http://test.lan/v1'), model: 'tiny'),
  );
}
