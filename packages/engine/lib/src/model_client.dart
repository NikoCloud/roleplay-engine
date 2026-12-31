import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Something went wrong with the model, said in plain words.
class ModelException implements Exception {
  const ModelException(this.message, {this.status});
  final String message;

  /// The server's error number, when it sent one.
  final int? status;
  @override
  String toString() => message;
}

/// Where a model is and which one to use. [key] must never be logged.
class ModelConnection {
  const ModelConnection({
    required this.address,
    required this.model,
    this.key = '',
    this.id = '',
  });

  factory ModelConnection.fromJson(Map<String, Object?> json) =>
      ModelConnection(
        address: Uri.parse(json['address']! as String),
        model: json['model']! as String,
        key: json['key'] as String? ?? '',
        id: json['id'] as String? ?? '',
      );

  final Uri address;
  final String model;
  final String key;

  /// What a chat remembers its own model by.
  final String id;

  /// With the key, so this only ever goes into secure storage.
  Map<String, Object?> toJson() => {
    'address': '$address',
    'model': model,
    'key': key,
    'id': id,
  };

  @override
  String toString() => 'ModelConnection($address, $model)';
}

/// How replies are written. Anything null is left to the server.
class ReplySettings {
  const ReplySettings({
    this.temperature,
    this.maxTokens,
    this.contextTokens = 12000,
    this.topP,
    this.topK,
    this.minP,
    this.repeatPenalty,
  });

  factory ReplySettings.fromJson(Map<String, Object?> json) {
    num? number(String name) => switch (json[name]) {
      final num value => value,
      _ => null,
    };
    return ReplySettings(
      temperature: number('temperature')?.toDouble(),
      maxTokens: number('maxTokens')?.toInt(),
      contextTokens: number('contextTokens')?.toInt() ?? 12000,
      topP: number('topP')?.toDouble(),
      topK: number('topK')?.toInt(),
      minP: number('minP')?.toDouble(),
      repeatPenalty: number('repeatPenalty')?.toDouble(),
    );
  }

  Map<String, Object?> toJson() => {
    'temperature': temperature,
    'maxTokens': maxTokens,
    'contextTokens': contextTokens,
    'topP': topP,
    'topK': topK,
    'minP': minP,
    'repeatPenalty': repeatPenalty,
  };

  bool get hasExtras =>
      [topP, topK, minP, repeatPenalty].any((value) => value != null);

  /// A copy with the setting called [name] changed.
  ReplySettings having(String name, num? value) =>
      ReplySettings.fromJson({...toJson(), name: value});

  final double? temperature;
  final int? maxTokens;

  /// Which words the model may pick from. Not every service knows these.
  final double? topP;
  final int? topK;
  final double? minP;
  final double? repeatPenalty;

  /// Roughly how much of the story the model is sent.
  final int contextTokens;
}

/// One message of what the model is sent.
class PromptMessage {
  const PromptMessage(this.role, this.content, {this.pictures = const []});

  final String role;
  final String content;

  /// PNG or JPEG files that belong to it.
  final List<Uint8List> pictures;

  PromptMessage saying(String text) =>
      PromptMessage(role, text, pictures: pictures);

  Map<String, Object?> toJson() => {
    'role': role,
    // Plain text for everyone who doesn't need more, because some servers
    // only take that.
    'content': pictures.isEmpty
        ? content
        : [
            {'type': 'text', 'text': content},
            for (final picture in pictures)
              {
                'type': 'image_url',
                'image_url': {
                  'url':
                      'data:image/${picture.first == 0x89 ? 'png' : 'jpeg'}'
                      ';base64,${base64Encode(picture)}',
                },
              },
          ],
  };
}

/// Talks to any server that speaks the OpenAI chat format.
class ModelClient {
  ModelClient({http.Client Function()? newClient})
    : _newClient = newClient ?? http.Client.new;

  final http.Client Function() _newClient;

  /// Works out the address, tests it and lists the models.
  Future<({Uri address, List<String> models})> connect(
    String input, {
    String key = '',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    ModelException? problem;
    for (final address in _addressesFor(input)) {
      _protectKey(address, key);
      final client = _newClient();
      try {
        final request = http.Request('GET', _join(address, 'models'))
          ..followRedirects = false
          ..headers.addAll(_headers(key));
        final response = await http.Response.fromStream(
          await client.send(request),
        ).timeout(timeout);
        if (response.statusCode != 200) {
          problem = _problemFor(response.statusCode);
          // A wrong key is wrong at every path on this server.
          if (response.statusCode == 401 || response.statusCode == 403) break;
          continue;
        }
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final data = body is Map ? body['data'] : null;
        if (data is! List) {
          problem = const ModelException(
            "Something answered, but it isn't a model server.",
          );
          continue;
        }
        final models = [
          for (final item in data)
            if (item is Map && item['id'] is String) item['id'] as String,
        ];
        if (models.isEmpty) {
          throw const ModelException(
            'The server is on, but no model is loaded.',
          );
        }
        return (address: address, models: models);
      } on FormatException {
        problem = const ModelException(
          "Something answered, but it isn't a model server.",
        );
      } on TimeoutException {
        problem = const ModelException(
          "The server didn't answer in time. Check that it's on and that "
          'this device can reach it.',
        );
        break;
      } on IOException {
        problem = _unreachable;
        break;
      } on http.ClientException {
        problem = _unreachable;
        break;
      } finally {
        client.close();
      }
    }
    throw problem!;
  }

  /// Streams a reply. Each event is the whole visible reply so far.
  ///
  /// Cancelling hangs up at once, even while the model is still silent.
  /// [onThinking] hears everything the model has thought so far.
  Stream<String> reply(
    ModelConnection connection,
    List<PromptMessage> prompt, {
    ReplySettings settings = const ReplySettings(),
    void Function(String thinking)? onThinking,
  }) {
    final client = _newClient();
    late final StreamController<String> out;
    StreamSubscription<String>? reading;
    out = StreamController(
      onListen: () => reading = _read(
        client,
        connection,
        prompt,
        settings,
        onThinking,
      ).listen(out.add, onError: out.addError, onDone: out.close),
      onCancel: () {
        // Hanging up makes the reader fail, and nobody needs to hear that.
        reading?.cancel().ignore();
        client.close();
      },
    );
    return out.stream;
  }

  Stream<String> _read(
    http.Client client,
    ModelConnection connection,
    List<PromptMessage> prompt,
    ReplySettings settings,
    void Function(String thinking)? onThinking,
  ) async* {
    try {
      _protectKey(connection.address, connection.key);
      final request =
          http.Request('POST', _join(connection.address, 'chat/completions'))
            ..followRedirects = false
            ..headers.addAll(_headers(connection.key))
            ..headers['content-type'] = 'application/json'
            ..body = jsonEncode({
              'model': connection.model,
              'stream': true,
              'temperature': ?settings.temperature,
              'max_tokens': ?settings.maxTokens,
              'top_p': ?settings.topP,
              'top_k': ?settings.topK,
              'min_p': ?settings.minP,
              // Servers don't agree on what this one is called.
              'repeat_penalty': ?settings.repeatPenalty,
              'repetition_penalty': ?settings.repeatPenalty,
              'messages': [for (final message in prompt) message.toJson()],
            });
      // Reading a long chat can take a while before the first word.
      const patience = Duration(minutes: 3);
      final response = await client.send(request).timeout(patience);
      if (response.statusCode != 200) {
        throw response.statusCode == 400 && settings.hasExtras
            ? const ModelException(
                "The server refused the request. It may not know Top-P, Top-K, "
                'Min-P or the repeat penalty, so try leaving those to it.',
                status: 400,
              )
            : _problemFor(response.statusCode);
      }

      final raw = StringBuffer();
      final apart = StringBuffer();
      var shown = '';
      var thought = '';
      void think() {
        final now = [
          '$apart'.trim(),
          reasoningIn('$raw'),
        ].where((text) => text.isNotEmpty).join('\n\n');
        if (now != thought) onThinking?.call(thought = now);
      }

      var finished = false;
      final lines = response.stream
          .timeout(patience)
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data == '[DONE]') {
          finished = true;
          break;
        }
        final event = jsonDecode(data);
        if (event is! Map) continue;
        if (event['error'] != null) {
          throw const ModelException('The model server reported a problem.');
        }
        final choices = event['choices'];
        if (choices is! List || choices.isEmpty) continue;
        final choice = choices.first as Map;
        if (choice['finish_reason'] != null) finished = true;
        final delta = choice['delta'];
        if (delta is! Map) continue;
        if (delta['reasoning_content'] ?? delta['reasoning']
            case final String more when more.isNotEmpty) {
          apart.write(more);
          think();
        }
        final text = delta['content'];
        if (text is! String || text.isEmpty) continue;
        raw.write(text);
        think();
        final visible = withoutReasoning(raw.toString());
        if (visible != shown) yield shown = visible;
      }
      if (!finished) throw _dropped;
      if (shown.trim().isEmpty) {
        if (thought.isNotEmpty) {
          throw const ModelException(
            'The model only thought and never answered. Raise “Longest '
            'reply” in Settings, or try again.',
          );
        }
        throw const ModelException('The model sent an empty reply. Try again.');
      }
    } on TimeoutException {
      throw const ModelException('The model stopped answering.');
    } on FormatException {
      throw const ModelException(
        "The model server sent something the app can't read.",
      );
    } on IOException {
      throw _dropped;
    } on http.ClientException {
      throw _dropped;
    } finally {
      client.close();
    }
  }

  static const _unreachable = ModelException(
    "Can't reach that address. Check that the server is on and that this "
    'device is on the same network.',
  );
  static const _dropped = ModelException(
    'The connection to the model was lost.',
  );

  static ModelException _problemFor(int status) => ModelException(
    switch (status) {
      401 || 403 => "The server didn't accept the key.",
      404 => "The server is on, but that isn't a chat address.",
      429 => 'The service says to slow down, or the account is out of credit.',
      >= 500 => 'The model server had a problem (error $status).',
      _ => 'The server refused the request (error $status).',
    },
    status: status,
  );

  static Map<String, String> _headers(String key) => {
    if (key.isNotEmpty) 'authorization': 'Bearer $key',
  };

  static Uri _join(Uri base, String path) =>
      base.replace(path: '${base.path}/$path');

  static List<Uri> _addressesFor(String input) {
    var text = input.trim();
    if (text.isEmpty) throw const ModelException('Enter an address first.');
    if (looksLikeKey(text)) {
      throw const ModelException(
        'That looks like a key. Put it in the key box, and the '
        "service's address here.",
      );
    }
    if (!text.contains('://')) {
      final host = Uri.tryParse('http://$text')?.host ?? '';
      text = '${isPrivateHost(host) ? 'http' : 'https'}://$text';
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty || !uri.scheme.startsWith('http')) {
      throw const ModelException("That doesn't look like an address.");
    }
    final path = uri.path
        .replaceFirst(RegExp(r'/(?:chat/completions|models)/?$'), '')
        .replaceFirst(RegExp(r'/+$'), '');
    final base = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    );
    return [if (!path.endsWith('/v1')) base.replace(path: '$path/v1'), base];
  }

  /// A key must not cross the internet unencrypted.
  static void _protectKey(Uri address, String key) {
    if (key.isNotEmpty &&
        address.scheme != 'https' &&
        !isPrivateHost(address.host)) {
      throw const ModelException(
        "That address isn't secure, so the key wasn't sent. Use one that "
        'starts with https.',
      );
    }
  }
}

/// Whether [text] is probably an API key, not something meant to be read.
bool looksLikeKey(String text) => RegExp(
  r'(?:^|\s)(?:(?:sk|pk|gsk|xai|hf|nvapi)[-_][\w-]{16,}|AIza[\w-]{20,})',
).hasMatch(text);

/// Whether [host] is this device or on a home, office or tailnet network.
bool isPrivateHost(String host) {
  final ip = InternetAddress.tryParse(host);
  if (ip == null) {
    return host == 'localhost' ||
        !host.contains('.') ||
        host.endsWith('.local') ||
        host.endsWith('.lan') ||
        host.endsWith('.ts.net');
  }
  if (ip.isLoopback) return true;
  final b = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv6) return (b[0] & 0xfe) == 0xfc;
  return b[0] == 10 ||
      (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 100 && b[1] >= 64 && b[1] < 128);
}

/// A model's private reasoning, when it's mixed into the reply.
String reasoningIn(String raw) {
  const open = '<think>';
  final end = raw.lastIndexOf('</think>');
  final text = (end < 0 ? raw : raw.substring(0, end)).trimLeft();
  if (text.startsWith(open)) return text.substring(open.length).trim();
  // Some servers leave out the opening mark.
  return end < 0 ? '' : text.trim();
}

/// Hides a model's private reasoning when it's mixed into the reply.
String withoutReasoning(String raw) {
  const open = '<think>';
  const close = '</think>';
  final end = raw.lastIndexOf(close);
  if (end >= 0) return raw.substring(end + close.length).trimLeft();
  final text = raw.trimLeft();
  if (text.startsWith(open) || open.startsWith(text)) return '';
  return text;
}
