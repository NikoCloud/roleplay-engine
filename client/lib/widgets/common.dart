import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../look.dart';

/// A card's picture, or a plain color and first letter when it has none.
class CharacterArt extends StatelessWidget {
  const CharacterArt({required this.card, this.letterSize = 40, super.key});

  final CharacterCard card;
  final double letterSize;

  @override
  Widget build(BuildContext context) {
    final color = plainColorOf(card.name);
    final backdrop = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(color, Colors.white, 0.12)!,
            Color.lerp(color, Colors.black, 0.45)!,
          ],
        ),
      ),
      child: Center(
        child: Text(
          card.name.characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: titleFont,
            fontSize: letterSize,
            color: Colors.white70,
          ),
        ),
      ),
    );
    final art = card.art;
    return art == null
        ? backdrop
        : Image.memory(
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

/// A character's round picture.
class CharacterFace extends StatelessWidget {
  const CharacterFace({required this.card, this.size = 52, super.key});

  final CharacterCard card;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: ClipOval(
      child: CharacterArt(card: card, letterSize: size * 0.45),
    ),
  );
}

/// Art with words along the bottom, readable on any picture.
class ArtCard extends StatelessWidget {
  const ArtCard({
    required this.card,
    required this.onTap,
    required this.child,
    this.onOptions,
    this.letterSize = 64,
    super.key,
  });

  final CharacterCard card;
  final VoidCallback onTap;
  final VoidCallback? onOptions;
  final double letterSize;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: Stack(
      fit: StackFit.expand,
      children: [
        CharacterArt(card: card, letterSize: letterSize),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.3, 0.62, 1],
              colors: [Color(0x00000000), Color(0xB3000000), Color(0xE6000000)],
            ),
          ),
        ),
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            onLongPress: onOptions,
            onSecondaryTap: onOptions,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Padding(padding: const EdgeInsets.all(14), child: child),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The start of a text on one line.
String shortLine(String text) {
  final line = text.replaceAll('*', '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return line.length > 160 ? '${line.substring(0, 159)}…' : line;
}

/// The large heading at the top of each main screen.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {this.actions = const [], super.key});

  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 12, 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.headlineLarge,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ...actions,
      ],
    ),
  );
}

typedef MenuChoice = ({IconData icon, String name, VoidCallback action});

/// A short menu that slides up from the bottom.
Future<void> showChoices(BuildContext context, List<MenuChoice> choices) async {
  final picked = await showModalBottomSheet<MenuChoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          children: [
            for (final choice in choices)
              ListTile(
                leading: Icon(choice.icon),
                title: Text(choice.name),
                onTap: () => Navigator.pop(context, choice),
              ),
          ],
        ),
      ),
    ),
  );
  picked?.action();
}

/// Asks for a line of text. Null when the user backs out.
Future<String?> askForText(
  BuildContext context, {
  required String title,
  required String value,
  String hint = '',
  int lines = 1,
  String action = 'Save',
}) async {
  final box = TextEditingController(text: value);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 480,
        child: TextField(
          controller: box,
          autofocus: true,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 8,
          decoration: InputDecoration(hintText: hint, hintMaxLines: 3),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, box.text.trim()),
          child: Text(action),
        ),
      ],
    ),
  );
}

/// Asks before something is lost for good.
Future<bool> confirmDelete(
  BuildContext context,
  String title,
  String text, {
  String action = 'Delete',
  String back = 'Keep',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(back),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
