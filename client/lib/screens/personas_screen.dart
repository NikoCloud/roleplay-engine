import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/common.dart';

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
    return Scaffold(
      appBar: AppBar(title: const Text('Personas')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, app, null),
        icon: const Icon(Icons.add),
        label: const Text('New persona'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                for (final (index, persona) in personas.indexed)
                  ListTile(
                    leading: Icon(
                      index == app.personaIndex
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    selected: index == app.personaIndex,
                    title: Text(
                      persona.name.isEmpty ? 'No name yet' : persona.name,
                    ),
                    subtitle: persona.about.isEmpty
                        ? null
                        : Text(
                            persona.about,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                    onTap: () => app.savePersonas(personas, index),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Edit ${persona.name}',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _edit(context, app, index),
                        ),
                        if (personas.length > 1)
                          IconButton(
                            tooltip: 'Delete ${persona.name}',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              if (!await confirmDelete(
                                context,
                                'Delete this persona?',
                                'Your chats stay as they are.',
                              )) {
                                return;
                              }
                              final using = app.personaIndex;
                              app.savePersonas(
                                [...personas]..removeAt(index),
                                using > index ? using - 1 : using,
                              );
                            },
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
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
