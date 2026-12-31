import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../files.dart';
import '../widgets/common.dart';
import '../widgets/items_page.dart';
import 'settings_screen.dart';

Future<void> openPresets(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const PresetsScreen()),
);

/// Saved ways of writing.
class PresetsScreen extends StatelessWidget {
  const PresetsScreen({super.key});

  Future<void> _edit(BuildContext context, AppModel app, Preset? from) async {
    final saved = await Navigator.push(
      context,
      MaterialPageRoute<Preset>(builder: (_) => PresetEditor(from: from)),
    );
    if (saved != null) app.savePreset(saved);
  }

  Future<void> _import(BuildContext context, AppModel app) async {
    for (final (:name, :json) in await pickJson(context, 'Presets')) {
      final preset = Preset.read(json, name: name);
      if (preset != null) {
        app.savePreset(preset, isNew: true);
      } else if (context.mounted) {
        say(context, "$name isn't a preset.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ItemsPage(
      title: 'Presets',
      help:
          'Instructions for how replies are written. The marked one is used '
          'everywhere, and a chat can use another one. SillyTavern chat '
          'presets open too.',
      addLabel: 'New preset',
      onAdd: () => _edit(context, app, null),
      actions: [
        IconButton(
          tooltip: 'Import presets',
          icon: const Icon(Icons.file_open_outlined),
          onPressed: () => _import(context, app),
        ),
      ],
      items: [
        Item(
          title: 'None',
          subtitle: "The app's own way",
          leading: pickedMark(app.preset == null),
          selected: app.preset == null,
          onTap: () => app.usePreset(null),
        ),
        for (final preset in app.presets)
          Item(
            title: preset.name,
            subtitle: shortLine('${preset.instructions} ${preset.last}'),
            leading: pickedMark(preset.id == app.preset?.id),
            selected: preset.id == app.preset?.id,
            onTap: () => app.usePreset(preset.id),
            trailing: IconButton(
              tooltip: 'Edit ${preset.name}',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(context, app, preset),
            ),
            more: [
              (
                icon: Icons.save_alt,
                name: 'Save to a file',
                action: () => shareJson(context, preset.name, preset.toJson()),
              ),
            ],
            onDelete: () => app.deletePreset(preset.id),
          ),
      ],
    );
  }
}

class PresetEditor extends StatefulWidget {
  const PresetEditor({this.from, super.key});

  final Preset? from;

  @override
  State<PresetEditor> createState() => _PresetEditorState();
}

class _PresetEditorState extends State<PresetEditor> {
  late final _name = TextEditingController(text: widget.from?.name);
  late final _instructions = TextEditingController(
    text: widget.from?.instructions,
  );
  late final _last = TextEditingController(text: widget.from?.last);
  late ReplySettings? _replies = widget.from?.replies;

  @override
  void dispose() {
    _name.dispose();
    _instructions.dispose();
    _last.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    title: widget.from == null ? 'New preset' : 'Edit preset',
    onSave: () => Navigator.pop(
      context,
      Preset(
        id: widget.from?.id ?? '',
        name: _name.text.trim().isEmpty ? 'My preset' : _name.text.trim(),
        instructions: _instructions.text.trim(),
        last: _last.text.trim(),
        replies: _replies,
      ),
    ),
    children: [
      EditBox('Name', _name, lines: 1),
      EditBox('How to write', _instructions, lines: 6),
      EditBox(
        'A last reminder',
        _last,
        help: 'Told right before every reply, where models mind it the most.',
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Its own reply settings'),
        subtitle: const Text('Such as creativity and the longest reply.'),
        value: _replies != null,
        onChanged: (value) => setState(
          () => _replies = value ? AppScope.of(context).replies : null,
        ),
      ),
      if (_replies case final replies?)
        ReplyControls(
          now: replies,
          onChange: (value) => setState(() => _replies = value),
        ),
    ],
  );
}
