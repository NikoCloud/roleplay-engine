import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

const _files = MethodChannel('roleplay_app/files');

/// Asks where to put a file and writes it. False when the user backs out.
Future<bool> saveFileAs(
  String name,
  Uint8List bytes, {
  required String type,
}) async {
  if (Platform.isAndroid) {
    return await _files.invokeMethod<bool>('save', {
          'name': name,
          'bytes': bytes,
          'type': type,
        }) ??
        false;
  }
  final ending = name.split('.').last;
  final place = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: [
      XTypeGroup(label: ending.toUpperCase(), extensions: [ending]),
    ],
  );
  if (place == null) return false;
  // Windows leaves the ending off when the user types their own name.
  final path = place.path.toLowerCase().endsWith('.$ending')
      ? place.path
      : '${place.path}.$ending';
  await File(path).writeAsBytes(bytes, flush: true);
  return true;
}
