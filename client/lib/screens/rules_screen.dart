import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../files.dart';
import '../widgets/items_page.dart';

Future<void> openRules(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const RulesScreen()),
);

/// Find and replace, for what is shown and what is sent.
class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  Future<void> _import(BuildContext context, AppModel app) async {
    for (final (:name, :json) in await pickJson(context, 'Text rules')) {
      final ours = json is Map<String, Object?> ? json['rules'] : null;
      final found = [
        if (ours is List)
          for (final item in ours.whereType<Map<String, Object?>>())
            TextRule.fromJson(item)
        else
          for (final item in json is List ? json : [json])
            ?TextRule.fromScript(item),
      ];
      var skipped = 0;
      for (final rule in found) {
        if (await rule.check() == null) {
          app.rules = [...app.rules, rule];
        } else {
          skipped++;
        }
      }
      if (!context.mounted) return;
      if (found.isEmpty) say(context, '$name has no text rules.');
      if (skipped > 0) {
        say(context, "$skipped in $name don't work here and were left out.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rules = app.rules;
    Future<void> edit(int? index) async {
      final saved = await Navigator.push(
        context,
        MaterialPageRoute<TextRule>(
          builder: (_) => RuleEditor(from: index == null ? null : rules[index]),
        ),
      );
      if (saved == null) return;
      app.rules = index == null
          ? [...rules, saved]
          : ([...rules]..[index] = saved);
    }

    return ItemsPage(
      title: 'Text rules',
      help:
          'Find and replace, from top to bottom. What is saved never changes, '
          'so turning a rule off brings everything back. SillyTavern regex '
          'scripts open too.',
      addLabel: 'New rule',
      onAdd: () => edit(null),
      actions: [
        IconButton(
          tooltip: 'Import text rules',
          icon: const Icon(Icons.file_open_outlined),
          onPressed: () => _import(context, app),
        ),
        if (rules.isNotEmpty)
          IconButton(
            tooltip: 'Save all to a file',
            icon: const Icon(Icons.save_alt),
            onPressed: () => shareJson(context, 'Text rules', {
              'rules': [for (final rule in rules) rule.toJson()],
            }),
          ),
      ],
      items: [
        for (final (index, rule) in rules.indexed)
          Item(
            title: rule.name,
            subtitle: '${rule.find} → ${rule.replace}',
            trailing: Switch(
              value: rule.on,
              onChanged: (value) =>
                  app.rules = [...rules]..[index] = rule.turned(on: value),
            ),
            onTap: () => edit(index),
            more: [
              if (index > 0)
                (
                  icon: Icons.arrow_upward,
                  name: 'Move up',
                  action: () => app.rules = [...rules]
                    ..removeAt(index)
                    ..insert(index - 1, rule),
                ),
            ],
            onDelete: () => app.rules = [...rules]..removeAt(index),
          ),
      ],
    );
  }
}

class RuleEditor extends StatefulWidget {
  const RuleEditor({this.from, super.key});

  final TextRule? from;

  @override
  State<RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<RuleEditor> {
  late final TextRule _from = widget.from ?? TextRule(name: '', find: '');
  late final _name = TextEditingController(text: _from.name);
  late final _find = TextEditingController(text: _from.find);
  late final _replace = TextEditingController(text: _from.replace);
  late bool _isPattern = _from.isPattern;
  late bool _anyCase = _from.anyCase;
  late bool _shown = _from.shown;
  late bool _sent = _from.sent;
  late bool _replies = _from.replies;
  late bool _mine = _from.mine;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    _find.dispose();
    _replace.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final rule = TextRule(
      name: _name.text.trim().isEmpty ? _find.text : _name.text.trim(),
      find: _find.text,
      replace: _replace.text,
      isPattern: _isPattern,
      anyCase: _anyCase,
      shown: _shown,
      sent: _sent,
      replies: _replies,
      mine: _mine,
      on: _from.on,
    );
    final problem = await rule.check();
    if (!mounted) return;
    problem == null
        ? Navigator.pop(context, rule)
        : setState(() => _problem = problem);
  }

  Widget _switch(String title, bool value, ValueChanged<bool> set) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        value: value,
        onChanged: (value) => setState(() => set(value)),
      );

  @override
  Widget build(BuildContext context) => EditorPage(
    title: widget.from == null ? 'New rule' : 'Edit rule',
    problem: _problem,
    onSave: _save,
    children: [
      EditBox('Name', _name, lines: 1),
      EditBox('Find', _find, lines: 1),
      EditBox(
        'Replace with',
        _replace,
        lines: 1,
        help: _isPattern
            ? r'$1 is the first group, and $0 is everything that was found.'
            : 'Leave it empty to remove the text.',
      ),
      _switch('In their replies', _replies, (value) => _replies = value),
      _switch('In my messages', _mine, (value) => _mine = value),
      _switch('Change what I see', _shown, (value) => _shown = value),
      _switch('Change what the model gets', _sent, (value) => _sent = value),
      _switch(
        'Capital letters matter',
        !_anyCase,
        (value) => _anyCase = !value,
      ),
      _switch(
        'It is a pattern (regular expression)',
        _isPattern,
        (value) => _isPattern = value,
      ),
    ],
  );
}
