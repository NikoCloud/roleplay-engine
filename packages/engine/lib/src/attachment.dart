import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

/// A file that can't be used, with a reason a person can read.
class FileException implements Exception {
  const FileException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A picture or document that goes with a message. The file itself is kept
/// once in the story file, under its [id].
class Attachment {
  const Attachment({
    required this.id,
    required this.name,
    required this.isPicture,
    required this.size,
  });

  factory Attachment.fromJson(Map<String, Object?> json) => Attachment(
    id: json['id']! as String,
    name: json['name']! as String,
    isPicture: json['picture'] == true,
    size: json['size']! as int,
  );

  /// Made from what's in it, so the same file is never kept twice.
  static String idOf(Uint8List bytes) => '${sha256.convert(bytes)}';

  final String id;
  final String name;
  final bool isPicture;

  /// In bytes.
  final int size;

  /// How the character notices it, without what's in it.
  String get mention =>
      '[Shows ${isPicture ? 'a picture' : 'a document'}: $name]';

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'picture': isPicture,
    'size': size,
  };
}

/// A file the user picked, not kept anywhere yet.
class NewFile {
  NewFile.picture(this.name, this.bytes) : isPicture = true;
  NewFile.document(this.name, String text)
    : bytes = utf8.encode(text),
      isPicture = false;

  final String name;
  final Uint8List bytes;
  final bool isPicture;

  String get text => isPicture ? '' : utf8.decode(bytes);
}

const _mostLetters = 400000;

/// The words in a text or Word file.
String documentText(String name, Uint8List bytes) {
  final ending = name.split('.').last.toLowerCase();
  if (ending == 'pdf') {
    throw const FileException(
      "PDF files can't be read yet. A text or Word file works.",
    );
  }
  final String text;
  try {
    text = ending == 'docx' ? _wordText(bytes) : utf8.decode(bytes);
  } on FileException {
    rethrow;
  } catch (_) {
    throw FileException("“$name” has no text the app can read.");
  }
  final clean = text.replaceAll('\r\n', '\n').replaceAll('\uFEFF', '').trim();
  if (clean.isEmpty || clean.contains('\u0000')) {
    throw FileException("“$name” has no text the app can read.");
  }
  return clean.length > _mostLetters ? clean.substring(0, _mostLetters) : clean;
}

String _wordText(Uint8List bytes) {
  final page = ZipDecoder().decodeBytes(bytes).findFile('word/document.xml')!;
  // A small file can unpack into something huge.
  if (page.size > 30 * 1024 * 1024) {
    throw const FileException('That document is too big.');
  }
  return utf8
      .decode(page.readBytes()!)
      .replaceAll(RegExp(r'</w:p>|<w:br(?: [^>]*)?/?>'), '\n')
      .replaceAll(RegExp(r'<w:tab ?/>'), '\t')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}

/// Whether [bytes] start like a picture this app makes or keeps.
bool isPictureFile(Uint8List bytes) =>
    bytes.length > 8 &&
    (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff ||
        bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4e);
