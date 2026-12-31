import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:engine/engine.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../app_model.dart';

/// The longest side a picture is sent with. Models see no more than this.
const _side = 1536;

/// Turns any picture into a small JPEG. That also removes what a phone hides
/// in its photos, such as where they were taken.
Future<Uint8List> preparePicture(Uint8List bytes) async {
  final ui.Image picture;
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    picture = (await codec.getNextFrame()).image;
    codec.dispose();
  } catch (_) {
    throw const FileException("That picture couldn't be opened.");
  }
  final scale = min(1.0, _side / max(picture.width, picture.height));
  final width = max(1, (picture.width * scale).round());
  final height = max(1, (picture.height * scale).round());
  final recorder = ui.PictureRecorder();
  // JPEG has no see-through parts, so those turn white.
  ui.Canvas(recorder)
    ..drawColor(Colors.white, BlendMode.src)
    ..drawImageRect(
      picture,
      Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble()),
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
  final small = await recorder.endRecording().toImage(width, height);
  picture.dispose();
  final pixels = (await small.toByteData())!;
  small.dispose();
  return compute(_toJpeg, (width, height, pixels.buffer));
}

Uint8List _toJpeg((int, int, ByteBuffer) it) => img.encodeJpg(
  img.Image.fromBytes(
    width: it.$1,
    height: it.$2,
    bytes: it.$3,
    numChannels: 4,
  ),
  quality: 88,
);

/// The files waiting above the text box.
class WaitingFiles extends StatelessWidget {
  const WaitingFiles({required this.files, required this.onRemove, super.key});

  final List<NewFile> files;
  final ValueChanged<NewFile> onRemove;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final file in files)
            InputChip(
              avatar: file.isPicture
                  ? CircleAvatar(
                      backgroundImage: ResizeImage(
                        MemoryImage(file.bytes),
                        width: 96,
                      ),
                    )
                  : const Icon(Icons.description_outlined),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(file.name, overflow: TextOverflow.ellipsis),
              ),
              deleteButtonTooltipMessage: 'Remove ${file.name}',
              onDeleted: () => onRemove(file),
            ),
        ],
      ),
    ),
  );
}

/// The pictures and documents in a message that was sent.
class SentFiles extends StatelessWidget {
  const SentFiles(this.files, {super.key});

  final List<Attachment> files;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final file in files)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: file.isPicture ? _Picture(file) : _Document(file),
        ),
    ],
  );
}

class _Picture extends StatefulWidget {
  const _Picture(this.file);

  final Attachment file;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  // Read once, not every time the chat is redrawn.
  late final Uint8List? _bytes = AppScope.of(
    context,
  ).store.file(widget.file.id);

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return Text(widget.file.mention);
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(title: Text(widget.file.name)),
            body: InteractiveViewer(
              maxScale: 6,
              child: Center(child: Image.memory(bytes)),
            ),
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: Image.memory(
            bytes,
            cacheWidth: 900,
            gaplessPlayback: true,
            semanticLabel: 'A picture you showed: ${widget.file.name}',
            errorBuilder: (_, _, _) => Text(widget.file.mention),
          ),
        ),
      ),
    );
  }
}

class _Document extends StatelessWidget {
  const _Document(this.file);

  final Attachment file;

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: const Icon(Icons.description_outlined),
    label: Text(file.name, overflow: TextOverflow.ellipsis),
    onPressed: () {
      final bytes = AppScope.of(context).store.file(file.id);
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(file.name)),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: SelectableText(
                  bytes == null
                      ? 'This document was cleaned up.'
                      : utf8.decode(bytes),
                  style: const TextStyle(height: 1.5),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
