import 'dart:typed_data';

import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

/// A card's picture, or a plain color and first letter when it has none.
class CharacterArt extends StatelessWidget {
  const CharacterArt({required this.card, this.letterSize = 40, super.key});

  final CharacterCard card;
  final double letterSize;

  @override
  Widget build(BuildContext context) {
    final color = HSLColor.fromAHSL(
      1,
      card.name.codeUnits.fold(0, (sum, unit) => sum + unit * 7) % 360,
      0.35,
      0.3,
    ).toColor();
    final backdrop = ColoredBox(
      color: color,
      child: Center(
        child: Text(
          card.name.characters.first.toUpperCase(),
          style: TextStyle(fontSize: letterSize, color: Colors.white70),
        ),
      ),
    );
    final Uint8List? art = card.art;
    if (art == null) return backdrop;
    return Image.memory(
      art,
      fit: BoxFit.cover,
      // Faces are nearly always in the upper part.
      alignment: const Alignment(0, -0.7),
      cacheWidth: 1080,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => backdrop,
    );
  }
}

/// Asks before deleting something for good.
Future<bool> confirmDelete(
  BuildContext context,
  String title,
  String text,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ??
    false;
