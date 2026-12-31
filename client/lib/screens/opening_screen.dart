import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/items_page.dart';
import '../widgets/kinds.dart';

Future<void> openOpening(BuildContext context, int character, int opening) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => OpeningScreen(character: character, opening: opening),
      ),
    );

/// One opening in its colors, where the user can fix what's what.
class OpeningScreen extends StatefulWidget {
  const OpeningScreen({
    required this.character,
    required this.opening,
    super.key,
  });

  final int character;
  final int opening;

  @override
  State<OpeningScreen> createState() => _OpeningScreenState();
}

class _OpeningScreenState extends State<OpeningScreen> {
  final _text = KindController();
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final app = AppScope.of(context);
    _text.runs = kindsIn(
      app
          .profile(widget.character)
          .greetingsOf(app.card(widget.character))[widget.opening],
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _keep(String text) {
    AppScope.of(context).changeProfile(
      widget.character,
      (now) => now.withOpening(widget.opening, SortedOpening(text, own: true)),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    title: 'Opening ${widget.opening + 1}',
    onSave: () => _keep(fromKinds(_text.runs)),
    children: [
      const Help(
        'Select any text and tap what it is. Only the colors change here. '
        'The words are on the card.',
      ),
      // The same colors as in a chat, which is always dark.
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF0E1218),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            KindButtons(controller: _text),
            const SizedBox(height: 8),
            TextField(
              controller: _text,
              readOnly: true,
              maxLines: null,
              style: const TextStyle(height: 1.5),
              decoration: const InputDecoration(fillColor: Color(0xFF232A36)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () => _keep(
          AppScope.of(context).card(widget.character).greetings[widget.opening],
        ),
        child: const Text('Use it as the card has it'),
      ),
    ],
  );
}
