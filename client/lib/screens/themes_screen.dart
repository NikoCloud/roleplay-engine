import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../chat_look.dart';
import '../files.dart';
import '../widgets/items_page.dart';
import '../widgets/kinds.dart';

Future<void> openThemes(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const ThemesScreen()),
);

/// How chats look.
class ThemesScreen extends StatelessWidget {
  const ThemesScreen({super.key});

  Future<void> _edit(BuildContext context, AppModel app, ChatLook from) async {
    final saved = await Navigator.push(
      context,
      MaterialPageRoute<ChatLook>(builder: (_) => ThemeEditor(from: from)),
    );
    if (saved != null) app.saveTheme(saved);
  }

  Future<void> _import(BuildContext context, AppModel app) async {
    for (final (:name, :json) in await pickJson(context, 'Themes')) {
      if (json is Map<String, Object?> && json['format'] == ChatLook.format) {
        app.saveTheme(ChatLook.fromJson({...json, 'id': ''}));
      } else if (context.mounted) {
        say(context, "$name isn't a theme.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final own = app.themes;
    return ItemsPage(
      title: 'Chat themes',
      help:
          'The marked one is used everywhere, and a chat can use another one. '
          'Words that would be hard to read are made lighter or darker.',
      addLabel: 'New theme',
      onAdd: () => _edit(context, app, const ChatLook(name: 'My theme')),
      actions: [
        IconButton(
          tooltip: 'Import themes',
          icon: const Icon(Icons.file_open_outlined),
          onPressed: () => _import(context, app),
        ),
      ],
      items: [
        for (final look in [...ChatLook.builtIn, ...own])
          Item(
            title: look.name,
            leading: pickedMark(look.id == app.theme.id),
            selected: look.id == app.theme.id,
            onTap: () => app.useTheme(look.id),
            trailing: _Swatch(look),
            more: [
              if (own.contains(look))
                (
                  icon: Icons.edit_outlined,
                  name: 'Edit',
                  action: () => _edit(context, app, look),
                ),
              (
                icon: Icons.copy_all_outlined,
                name: 'Make a copy to change',
                action: () => _edit(
                  context,
                  app,
                  ChatLook.fromJson({
                    ...look.toJson(),
                    'id': '',
                    'name': 'My ${look.name.toLowerCase()}',
                  }),
                ),
              ),
              (
                icon: Icons.save_alt,
                name: 'Save to a file',
                action: () => shareJson(context, look.name, look.toJson()),
              ),
            ],
            onDelete: own.contains(look)
                ? () => app.deleteTheme(look.id)
                : null,
          ),
      ],
    );
  }
}

/// The two bubble colors side by side.
class _Swatch extends StatelessWidget {
  const _Swatch(this.look);

  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    final colors = _colorsOf(look);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final color in [colors.theirs, colors.mine])
          Container(
            width: 20,
            height: 20,
            margin: const EdgeInsets.only(left: 4),
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// Stands in for the colors of a character's picture.
final _anyone = ColorScheme.fromSeed(
  seedColor: const Color(0xFF5B6B8C),
  brightness: Brightness.dark,
);

ChatColors _colorsOf(ChatLook look) =>
    look.themeFor(_anyone).extension<ChatColors>()!;

class ThemeEditor extends StatefulWidget {
  const ThemeEditor({required this.from, super.key});

  final ChatLook from;

  @override
  State<ThemeEditor> createState() => _ThemeEditorState();
}

class _ThemeEditorState extends State<ThemeEditor> {
  late final _name = TextEditingController(text: widget.from.name);
  late ChatLook _look = widget.from;

  static const _parts = {
    'theirs': 'Their bubbles',
    'mine': 'My bubbles',
    'speech': 'Speech',
    'action': 'Actions',
    'thought': 'Thoughts',
    'direction': 'Directions',
    'accent': 'Buttons',
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    title: 'Theme',
    onSave: () => Navigator.pop(context, _look.having('name', _name.text)),
    children: [
      _Preview(_look),
      const SizedBox(height: 20),
      EditBox('Name', _name, lines: 1),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          for (final MapEntry(:key, :value) in ChatLook.fonts.entries)
            ButtonSegment(
              value: key,
              label: Text(value, style: TextStyle(fontFamily: key)),
            ),
        ],
        selected: {_look.font},
        onSelectionChanged: (picked) =>
            setState(() => _look = _look.having('font', picked.single)),
      ),
      const SizedBox(height: 12),
      for (final MapEntry(:key, :value) in _parts.entries)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(value),
          subtitle: Text(switch (_look.colors[key]) {
            final color? => hexOf(color),
            null when key == 'mine' || key == 'accent' => 'From the picture',
            null => "The app's",
          }),
          trailing: CircleAvatar(
            radius: 16,
            backgroundColor:
                _look.colors[key] ??
                switch (key) {
                  'mine' => _colorsOf(_look).mine,
                  'theirs' => _colorsOf(_look).theirs,
                  'accent' => _anyone.primary,
                  _ => PartKind.values.byName(key).color,
                },
          ),
          onTap: () async {
            final picked = await showDialog<_Picked>(
              context: context,
              builder: (_) =>
                  _ColorDialog(title: value, now: _look.colors[key]),
            );
            if (picked == null) return;
            setState(() => _look = _look.having(key, picked.color));
          },
        ),
    ],
  );
}

class _Preview extends StatelessWidget {
  const _Preview(this.look);

  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    final colors = _colorsOf(look);
    Widget bubble(List<(PartKind, String)> parts, {required bool mine}) =>
        Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: mine ? colors.mine : colors.theirs,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  fontFamily: colors.font,
                  fontSize: 16,
                  height: 1.5,
                ),
                children: [
                  for (final (kind, text) in parts)
                    TextSpan(
                      text: text,
                      style: colors.style(kind, mine: mine),
                    ),
                ],
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF3A4252),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          bubble([
            (PartKind.action, 'She opens the door. '),
            (PartKind.speech, 'You came back.'),
          ], mine: false),
          bubble([
            (PartKind.speech, 'I said I would. '),
            (PartKind.thought, 'She kept the light on.'),
          ], mine: true),
        ],
      ),
    );
  }
}

/// Null inside means to go back to the picture's or the app's color.
class _Picked {
  const _Picked(this.color);
  final Color? color;
}

class _ColorDialog extends StatefulWidget {
  const _ColorDialog({required this.title, required this.now});

  final String title;
  final Color? now;

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late final _hex = TextEditingController(
    text: widget.now == null ? '' : hexOf(widget.now!),
  );
  late HSLColor _color = HSLColor.fromColor(
    widget.now ?? const Color(0xFF5B6B8C),
  );

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set(HSLColor color) => setState(() {
    _color = color;
    _hex.text = hexOf(color.toColor());
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        child: Column(
          children: [
            Container(
              height: 56,
              decoration: BoxDecoration(
                color: _color.toColor(),
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            for (final (name, value, max, set) in [
              ('Color', _color.hue, 360.0, _color.withHue),
              ('Strength', _color.saturation, 1.0, _color.withSaturation),
              ('Light', _color.lightness, 1.0, _color.withLightness),
            ])
              Row(
                children: [
                  SizedBox(width: 76, child: Text(name)),
                  Expanded(
                    child: Slider(
                      value: value,
                      max: max,
                      semanticFormatterCallback: (value) =>
                          '$name ${(value / max * 100).round()}%',
                      onChanged: (value) => _set(set(value)),
                    ),
                  ),
                ],
              ),
            TextField(
              controller: _hex,
              decoration: const InputDecoration(labelText: 'Or its code'),
              onChanged: (text) {
                final color = colorFrom(text);
                if (color == null) return;
                setState(() => _color = HSLColor.fromColor(color));
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, const _Picked(null)),
        child: const Text('Automatic'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _Picked(_color.toColor())),
        child: const Text('Use it'),
      ),
    ],
  );
}
