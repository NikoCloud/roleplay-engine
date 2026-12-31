import 'dart:async';
import 'dart:convert';

import 'model_client.dart';

/// A small question to the model whose answer is a JSON object.
class Question {
  Question(
    this._client,
    this._model,
    this.prompt, {
    Duration limit = const Duration(minutes: 2),
  }) {
    _timer = Timer(
      limit,
      () => _end(const ModelException('The model took too long.')),
    );
    // The answer may fail before anyone waits for it.
    _answer.future.ignore();
    _ask(const ReplySettings(temperature: 0));
  }

  final ModelClient _client;
  final ModelConnection _model;
  final List<PromptMessage> prompt;
  final _answer = Completer<String>();
  late final Timer _timer;
  StreamSubscription<String>? _reading;
  String _text = '';

  /// Everything the model wrote. Fails with a [ModelException].
  Future<String> get answer => _answer.future;

  void cancel() => _end(const ModelException('Stopped.'));

  void _ask(ReplySettings settings) {
    _reading = _client
        .reply(_model, prompt, settings: settings)
        .listen(
          (text) => _text = text,
          onError: (Object error) {
            // Some services only take their own temperature.
            if (error is ModelException &&
                error.status == 400 &&
                settings.temperature != null) {
              _ask(const ReplySettings());
            } else {
              _end(error);
            }
          },
          onDone: () => _end(),
          cancelOnError: true,
        );
  }

  void _end([Object? error]) {
    if (_answer.isCompleted) return;
    _timer.cancel();
    unawaited(_reading?.cancel());
    if (error == null) {
      _answer.complete(_text);
    } else {
      _answer.completeError(
        error is ModelException
            ? error
            : const ModelException('Something went wrong with the model.'),
      );
    }
  }
}

/// The JSON object in [text], even with words or a code block around it.
Map<String, Object?>? jsonIn(String text) {
  final start = text.indexOf('{'), end = text.lastIndexOf('}');
  if (start < 0 || end < start) return null;
  try {
    final json = jsonDecode(text.substring(start, end + 1));
    return json is Map<String, Object?> ? json : null;
  } on FormatException {
    return null;
  }
}
