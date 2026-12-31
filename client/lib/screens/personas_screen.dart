import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/items_page.dart';

Future<void> openPersonas(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const PersonasScreen()),
);

/// Who the user can be in a story.
class PersonasScreen extends StatelessWidget {
  const PersonasScreen({super.key});

  Future<void> _edit(BuildContext context, AppModel app, int? index) async {
    final saved = await showDialog<Persona>(
      context: context,
      builder: (_) => _PersonaDialog(
        from: index == null ? const Persona() : app.personas[index],
      ),
    );
    if (saved == null) return;
    final list = [...app.personas];
    if (index == null) {
      list.add(saved);
    } else {
      list[index] = saved;
    }
    app.savePersonas(list, index == null ? list.length - 1 : app.personaIndex);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final personas = app.personas;
    return ItemsPage(
      title: 'Personas',
      addLabel: 'New persona',
      onAdd: () => _edit(context, app, null),
      items: [
        for (final (index, persona) in personas.indexed)
          Item(
            title: persona.name.isEmpty ? 'No name yet' : persona.name,
            subtitle: persona.about,
            leading: pickedMark(index == app.personaIndex),
            selected: index == app.personaIndex,
            onTap: () => app.savePersonas(personas, index),
            trailing: IconButton(
              tooltip: 'Edit ${persona.name}',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(context, app, index),
            ),
            deleteNote: 'Your chats stay as they are.',
            onDelete: personas.length == 1
                ? null
                : () {
                    final using = app.personaIndex;
                    app.savePersonas(
                      [...personas]..removeAt(index),
                      using > index ? using - 1 : using,
                    );
                  },
          ),
      ],
    );
  }
}

class _PersonaDialog extends StatefulWidget {
  const _PersonaDialog({required this.from});

  final Persona from;

  @override
  State<_PersonaDialog> createState() => _PersonaDialogState();
}

class _PersonaDialogState extends State<_PersonaDialog> {
  late final _name = TextEditingController(text: widget.from.name);
  late final _about = TextEditingController(text: widget.from.about);

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Who are you?'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _about,
              minLines: 4,
              maxLines: 10,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'What characters should know about you',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          Persona(name: _name.text.trim(), about: _about.text.trim()),
        ),
        child: const Text('Save'),
      ),
    ],
  );
}
