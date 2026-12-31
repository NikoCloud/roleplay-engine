import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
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

/// The same for a file that's already on the disk, which can be large.
Future<bool> saveCopyAs(String name, String path) async {
  if (Platform.isAndroid) {
    return await _files.invokeMethod<bool>('save', {
          'name': name,
          'path': path,
          'type': 'application/octet-stream',
        }) ??
        false;
  }
  final place = await getSaveLocation(suggestedName: name);
  if (place == null) return false;
  await File(path).copy(place.path);
  return true;
}

typedef PickedFile = ({String name, Uint8List bytes});

/// Lets the user pick files. Says so when one can't be used, and returns the
/// rest.
Future<List<PickedFile>> pickFiles(
  BuildContext context, {
  required String label,
  required List<String> endings,
  required List<String> types,
  bool several = false,
  int limit = 40 * 1024 * 1024,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));
  final group = [
    XTypeGroup(label: label, extensions: endings, mimeTypes: types),
  ];
  final List<XFile> files;
  try {
    files = several
        ? await openFiles(acceptedTypeGroups: group)
        : [?await openFile(acceptedTypeGroups: group)];
  } on Exception {
    say("The file picker didn't open.");
    return const [];
  }
  final picked = <PickedFile>[];
  for (final file in files) {
    try {
      if (await file.length() > limit) {
        say('${file.name} is too big.');
      } else {
        picked.add((name: file.name, bytes: await file.readAsBytes()));
      }
    } on Exception {
      say("${file.name} couldn't be opened.");
    }
  }
  return picked;
}

/// The JSON in a file, or null when it isn't any.
Object? jsonOf(Uint8List bytes) {
  try {
    final text = utf8.decode(bytes);
    return jsonDecode(text.startsWith('\uFEFF') ? text.substring(1) : text);
  } on FormatException {
    return null;
  }
}

/// Saves [json] as a file others can open, and says what came of it.
Future<void> shareJson(
  BuildContext context,
  String name,
  Map<String, Object?> json,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final clean = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ').trim();
  try {
    final saved = await saveFileAs(
      '${clean.isEmpty ? 'File' : clean}.json',
      utf8.encode(const JsonEncoder.withIndent(' ').convert(json)),
      type: 'application/json',
    );
    if (!saved) return;
    messenger.showSnackBar(const SnackBar(content: Text('Saved the file.')));
  } on Exception {
    messenger.showSnackBar(
      const SnackBar(content: Text("The file couldn't be saved.")),
    );
  }
}

/// Lets the user pick JSON files, by their names without the ending.
Future<List<({String name, Object? json})>> pickJson(
  BuildContext context,
  String label,
) async => [
  for (final file in await pickFiles(
    context,
    label: label,
    endings: ['json'],
    types: ['application/json', 'application/octet-stream'],
    several: true,
  ))
    (
      name: file.name.replaceAll(RegExp(r'\.json$'), ''),
      json: jsonOf(file.bytes),
    ),
];

/// A short message at the bottom.
void say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
