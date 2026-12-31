import 'message_part.dart';

/// A stretch of text that is all one kind, with its spaces and line breaks.
typedef KindRun = (PartKind, String);

// Every character's text is kept in one way of writing: "speech", *action*,
// ((thought)) and [Scene: direction]. The app shows colors instead.

/// How a model is told to write.
String howToWrite(String character) =>
    'In your replies, put what is said in "quotes", what is done between '
    "*asterisks*, $character's unspoken thoughts between ((double "
    'parentheses)), and what happens around them in [Scene: ...]. Use only '
    'the ones a reply needs, and leave no text outside them.';

final _scene = RegExp(r'\[\s*scene\s*:\s*', caseSensitive: false);
final _quoted = RegExp('["“][^"“”\n]+["”]');

/// The kinds in a character's text. Text by others that marks only its speech
/// is understood too.
List<KindRun> kindsIn(String text) {
  // A story written like a novel leaves its actions unmarked.
  final novel = !text.contains('*') && _quoted.hasMatch(text);
  final runs = <KindRun>[];
  final piece = StringBuffer();
  var star = false, quote = false, thought = false, scene = false;
  PartKind kind() => thought
      ? PartKind.thought
      : scene
      ? PartKind.direction
      : star || novel && !quote
      ? PartKind.action
      : PartKind.speech;
  void end() {
    if (piece.isEmpty) return;
    final now = kind();
    if (runs.isNotEmpty && runs.last.$1 == now) {
      runs.last = (now, '${runs.last.$2}$piece');
    } else {
      runs.add((now, '$piece'));
    }
    piece.clear();
  }

  for (var at = 0; at < text.length; at++) {
    final letter = text[at];
    final marked = thought || scene;
    if (!marked && text.startsWith('((', at)) {
      end();
      thought = true;
      at++;
    } else if (thought && text.startsWith('))', at)) {
      end();
      thought = false;
      at++;
    } else if (!marked &&
        letter == '[' &&
        _scene.matchAsPrefix(text, at) != null) {
      end();
      scene = true;
      at = _scene.matchAsPrefix(text, at)!.end - 1;
    } else if (scene && letter == ']') {
      end();
      scene = false;
    } else if (!marked && letter == '*') {
      end();
      star = !star;
    } else if (novel && !marked && '"“”'.contains(letter)) {
      if (!quote) end();
      quote = !quote;
      piece.write(letter);
      if (!quote) {
        // The closing mark still belongs to what was said.
        quote = true;
        end();
        quote = false;
      }
    } else {
      if (letter == '\n' && quote) {
        end();
        quote = false;
      }
      piece.write(letter);
    }
  }
  end();
  return runs;
}

/// A character's text without any marks, for a line in a list.
String withoutMarks(String text) =>
    kindsIn(text).map((run) => run.$2).join().replaceAll('*', '');

/// Writes [runs] in the one way every chat uses.
String fromKinds(List<KindRun> runs) {
  final lines = <List<KindRun>>[[]];
  for (final (kind, text) in runs) {
    for (final (index, part) in text.split('\n').indexed) {
      if (index > 0) lines.add([]);
      if (part.trim().isEmpty) continue;
      if (lines.last.isNotEmpty && lines.last.last.$1 == kind) {
        lines.last.last = (kind, '${lines.last.last.$2} ${part.trim()}');
      } else {
        lines.last.add((kind, part.trim()));
      }
    }
  }
  return lines
      .map((line) => line.map((run) => _marked(run.$1, run.$2)).join(' '))
      .join('\n')
      .trim();
}

String _marked(PartKind kind, String text) {
  if (!_hasWords(text)) return text.contains('*') ? '---' : text;
  switch (kind) {
    case PartKind.speech:
      final marks = RegExp('["“”]').allMatches(text).length;
      final fine =
          marks > 0 &&
          marks.isEven &&
          RegExp('^["“].*["”]\$', dotAll: true).hasMatch(text);
      return (fine ? text : '"${text.replaceAll(RegExp('["“”]'), '')}"')
          .replaceAll('*', '');
    case PartKind.action:
      return '*${text.replaceAll('*', '')}*';
    case PartKind.thought:
      // Many writers put one pair around a thought already.
      final bare = RegExp(r'^\(([^()]*)\)$').firstMatch(text)?.group(1) ?? text;
      return '((${bare.replaceAll('((', '(').replaceAll('))', ')')}))';
    case PartKind.direction:
      return '[Scene: '
          '${text.replaceAll('[', '(').replaceAll(']', ')')}]';
  }
}

final _marks = RegExp(
  r'\*[^*]*\*|\(\(.*?\)\)|\[\s*scene\s*:[^\]]*\]|["“][^"“”]*["”]',
  caseSensitive: false,
  dotAll: true,
);

/// Whether a character's text is written the way every chat is. A word or two
/// without marks isn't worth anyone's time.
bool isInFormat(String text) =>
    wordsOf(text.replaceAll(_marks, ' ')).length * 10 <= wordsOf(text).length;

final _notWords = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

bool _hasWords(String text) => wordsOf(text).isNotEmpty;

/// Only the letters and numbers of [text]. Two ways of writing the same words
/// have the same ones.
String wordsOf(String text) =>
    text.replaceAll(_scene, ' ').replaceAll(_notWords, '');

/// One sentence or marked stretch of an opening, to be given a kind.
class TextPiece {
  TextPiece(this.text, this.guess, {required this.line, this.marked = true});

  /// With its spaces, and without the marks around it.
  String text;

  /// What it most likely is, going by its marks alone.
  final PartKind guess;
  final int line;

  /// Whether something around it said so.
  final bool marked;

  /// How it was marked, for the model to see.
  String get hint => switch (guess) {
    PartKind.speech => text.trim(),
    PartKind.action => '*${text.trim()}*',
    PartKind.thought => '((${text.trim()}))',
    PartKind.direction => '[${text.trim()}]',
  };
}

/// A few words inside a sentence that are only stressed.
final _stressed = RegExp(
  r'(?<=[\p{L}\p{N}]\s)(\*{1,3}|_{1,3})'
  r'([^*_\s]+(?: [^*_\s]+){0,2})\1(?=[.,!?…;:"”]|\s\p{Ll}|(?<=[.!?…]\1)\s)',
  unicode: true,
);

/// Cuts an opening into pieces that are each one kind. Null when it's more
/// than a story, such as a web page, and is better left alone.
List<TextPiece>? piecesOf(String text) {
  if (RegExp(
    r'```|!\[|\]\(|<(?!/?(user|bot|char|start)\b)/?[a-z][^>]*>',
    caseSensitive: false,
  ).hasMatch(text)) {
    return null;
  }
  final hasQuotes = _quoted.hasMatch(text);
  final hasStars = text.contains('*');
  final pieces = <TextPiece>[];
  // With no marks at all, one sentence can hold both speech and "she says".
  final ends = RegExp(
    hasQuotes || hasStars ? r'''[.!?…。！？]['’)]*$''' : r'''[.!?…。！？,]['’)]*$''',
  );
  var star = false;
  for (final (line, raw) in text.replaceAll('\r', '').split('\n').indexed) {
    var source = raw;
    // A star before a list entry isn't the start of an action.
    if ('*'.allMatches(raw).length.isOdd) {
      source = source.replaceFirst(RegExp(r'^\s*\* '), '- ');
    }
    // Where quotes mark the speech, stars often only stress a word.
    if (hasQuotes) {
      source = source.replaceAllMapped(_stressed, (match) => match[2]!);
    }
    if (!_hasWords(source)) {
      if (source.trim().isNotEmpty) {
        pieces.add(TextPiece('---', PartKind.direction, line: line));
      }
      continue;
    }
    var quote = false, thought = false, brackets = 0;
    final now = StringBuffer();
    void end() {
      final said = '$now';
      now.clear();
      if (said.trim().isEmpty) return;
      final known = pieces.isNotEmpty && pieces.last.line == line;
      // Loose dots and commas stay with what they follow.
      if (!_hasWords(said) && known) {
        pieces.last.text += said;
        return;
      }
      pieces.add(
        TextPiece(
          said,
          thought
              ? PartKind.thought
              : brackets > 0
              ? PartKind.direction
              : quote
              ? PartKind.speech
              : star || hasQuotes && !hasStars
              ? PartKind.action
              : PartKind.speech,
          line: line,
          marked: thought || brackets > 0 || quote || star,
        ),
      );
    }

    for (var at = 0; at < source.length; at++) {
      final letter = source[at];
      final before = at == 0 ? ' ' : source[at - 1];
      final after = at + 1 < source.length ? source[at + 1] : ' ';
      if (source.startsWith('{{', at) && source.contains('}}', at)) {
        // Names and dice stay whole.
        final close = source.indexOf('}}', at) + 2;
        now.write(source.substring(at, close));
        at = close - 1;
      } else if (letter == '*' ||
          letter == '_' &&
              (before.trim().isEmpty != after.trim().isEmpty ||
                  !_hasWords(before) != !_hasWords(after))) {
        end();
        star = !star;
        while (at + 1 < source.length && source[at + 1] == letter) {
          at++;
        }
      } else if (source.startsWith('((', at)) {
        end();
        thought = true;
        at++;
      } else if (thought && source.startsWith('))', at)) {
        end();
        thought = false;
        at++;
      } else if (letter == '[') {
        end();
        brackets++;
        at += (_scene.matchAsPrefix(source, at)?.group(0)!.length ?? 1) - 1;
      } else if (letter == ']' && brackets > 0) {
        end();
        brackets--;
      } else if ('"“”'.contains(letter) &&
          !(RegExp(r'\d').hasMatch(before) && !quote)) {
        if (quote) {
          now.write(letter);
          end();
          quote = false;
        } else {
          end();
          quote = true;
          now.write(letter);
        }
      } else {
        now.write(letter);
        if (!quote && after.trim().isEmpty && ends.hasMatch('$now')) {
          end();
        }
      }
    }
    end();
  }
  return pieces;
}

/// Sorts an opening by its marks alone, or null when they leave doubt. Cards
/// usually mark either the speech or the actions, and the rest is the other.
String? sortedByMarks(String text) {
  final pieces = piecesOf(text);
  if (pieces == null || !pieces.any((piece) => piece.marked)) return null;
  final both = text.contains('*') && _quoted.hasMatch(text);
  if (both && !pieces.every((piece) => piece.marked)) return null;
  // Only brackets say nothing about the text outside them.
  if (!text.contains('*') &&
      !_quoted.hasMatch(text) &&
      !pieces.every((piece) => piece.marked)) {
    return null;
  }
  final sorted = fromPieces(pieces, [for (final piece in pieces) piece.guess]);
  return wordsOf(sorted) == wordsOf(text) ? sorted : null;
}

/// Puts [pieces] back together, each as the kind it was given.
String fromPieces(List<TextPiece> pieces, List<PartKind> kinds) {
  final runs = <KindRun>[];
  var line = 0;
  for (final (index, piece) in pieces.indexed) {
    if (piece.line > line) {
      runs.add((PartKind.speech, '\n' * (piece.line - line)));
      line = piece.line;
    }
    runs.add((kinds[index], piece.text));
  }
  return fromKinds(runs);
}
