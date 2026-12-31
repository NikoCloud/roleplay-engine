import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A stand-in model server that the test controls.
class FakeServer {
  FakeServer._(this._http) {
    _http.listen((request) async {
      final response = request.response;
      try {
        if (request.uri.path == '/v1/models' && key == null ||
            request.uri.path == '/v1/models' &&
                request.headers.value('authorization') == 'Bearer $key') {
          response.write(
            jsonEncode({
              'data': [
                for (final model in models) {'id': model},
              ],
            }),
          );
        } else if (request.uri.path == '/v1/chat/completions') {
          final prompt = await utf8.decodeStream(request);
          prompts.add(prompt);
          final special = answer?.call(prompt);
          if (special == '') {
            response.statusCode = 400;
            await response.close();
            return;
          }
          response.bufferOutput = false;
          for (final word in special == null ? words : [special]) {
            response.write(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'content': word},
                  },
                ],
              })}\n\n',
            );
            await response.flush();
            await Future<void>.delayed(pause);
          }
          if (hangUp) {
            (await response.detachSocket(writeHeaders: false)).destroy();
            return;
          }
          response.write('data: [DONE]\n\n');
        } else {
          response.statusCode = key == null ? 404 : 401;
        }
        await response.close();
      } on Exception {
        // The app hung up first.
      }
    });
  }

  static Future<FakeServer> start() async =>
      FakeServer._(await HttpServer.bind('127.0.0.1', 0));

  final HttpServer _http;
  final prompts = <String>[];
  List<String> models = ['tiny'];
  List<String> words = ['Hello', ' there.'];
  Duration pause = Duration.zero;
  bool hangUp = false;

  /// Answers some prompts differently. Null means [words], and an empty
  /// answer means the server refuses.
  String? Function(String prompt)? answer;
  String? key;

  int get port => _http.port;
  Uri get address => Uri.parse('http://127.0.0.1:$port/v1');
  Future<void> close() => _http.close(force: true);
}
