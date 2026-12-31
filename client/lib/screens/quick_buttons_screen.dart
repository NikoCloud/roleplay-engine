import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/items_page.dart';
import '../widgets/kinds.dart';

Future<void> openQuickButtons(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const QuickButtonsScreen()),
);

/// The user's own buttons above the text box.
class QuickButtonsScreen extends StatelessWidget {
  const QuickButtonsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final buttons = app.quickButtons;
    Future<void> edit(int? index) async {
      final saved = await Navigator.push(
        context,
        MaterialPageRoute<QuickButton>(
          builder: (_) =>
              _ButtonEditor(from: index == null ? null : buttons[index]),
        ),
      );
      if (saved == null) return;
      app.quickButtons = index == null
          ? [...buttons, saved]
          : ([...buttons]..[index] = saved);
    }

    return ItemsPage(
      title: 'Quick buttons',
      help:
          'Your own buttons above the text box, for what you write often. '
          'They can throw dice with {{roll:1d20}}, pick with '
          '{{random:rain,sun}}, and add the {{date}} or {{time}}.',
      addLabel: 'New button',
      onAdd: () => edit(null),
      items: [
        for (final (index, button) in buttons.indexed)
          Item(
            title: button.name,
            subtitle: button.parts.map((part) => part.text).join(' '),
            leading: Icon(button.sends ? Icons.send : Icons.edit_outlined),
            onTap: () => edit(index),
            more: [
              if (index > 0)
                (
                  icon: Icons.arrow_upward,
                  name: 'Move up',
                  action: () => app.quickButtons = [...buttons]
                    ..removeAt(index)
                    ..insert(index - 1, button),
                ),
            ],
            onDelete: () => app.quickButtons = [...buttons]..removeAt(index),
          ),
      ],
    );
  }
}

class _ButtonEditor extends StatefulWidget {
  const _ButtonEditor({this.from});

  final QuickButton? from;

  @override
  State<_ButtonEditor> createState() => _ButtonEditorState();
}

class _ButtonEditorState extends State<_ButtonEditor> {
  late final _name = TextEditingController(text: widget.from?.name);
  late final _text = KindController(widget.from?.parts ?? const []);
  late bool _sends = widget.from?.sends ?? false;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    title: widget.from == null ? 'New button' : 'Edit button',
    problem: _problem,
    onSave: () {
      final parts = _text.parts;
      if (parts.isEmpty) {
        setState(() => _problem = 'Say what the button writes.');
        return;
      }
      final name = _name.text.trim();
      Navigator.pop(
        context,
        QuickButton(
          name: name.isEmpty ? parts.first.text : name,
          parts: parts,
          sends: _sends,
        ),
      );
    },
    children: [
      EditBox('Name', _name, lines: 1),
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
              minLines: 2,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'What it writes',
                hintStyle: TextStyle(color: Color(0xFFABB1BD)),
                fillColor: Color(0xFF232A36),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Send it right away'),
        subtitle: const Text('Otherwise it goes into the text box.'),
        value: _sends,
        onChanged: (value) => setState(() => _sends = value),
      ),
    ],
  );
}
