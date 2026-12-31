import 'package:flutter/material.dart';

import 'common.dart';

/// One thing in a list the user keeps, such as a model or a persona.
class Item {
  const Item({
    required this.title,
    required this.onTap,
    this.subtitle = '',
    this.leading,
    this.trailing,
    this.selected = false,
    this.more = const [],
    this.onDelete,
    this.deleteNote = "This can't be undone.",
  });

  final String title;
  final String subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool selected;
  final VoidCallback onTap;

  /// What else can be done with it, besides deleting it.
  final List<MenuChoice> more;

  /// Null when it has to stay.
  final VoidCallback? onDelete;
  final String deleteNote;
}

/// The round mark that shows which one is in use.
Widget pickedMark(bool picked) =>
    Icon(picked ? Icons.radio_button_checked : Icons.radio_button_off);

/// A page with a list of things the user keeps, and a button to add one.
class ItemsPage extends StatelessWidget {
  const ItemsPage({
    required this.title,
    required this.items,
    required this.addLabel,
    required this.onAdd,
    this.help = '',
    this.above,
    this.actions = const [],
    super.key,
  });

  final String title;

  /// What these are for, shown above the list.
  final String help;

  /// Something between the explanation and the list, such as a search box.
  final Widget? above;
  final List<Item> items;
  final String addLabel;
  final VoidCallback onAdd;
  final List<Widget> actions;

  Future<void> _delete(BuildContext context, Item item) async {
    if (await confirmDelete(
      context,
      'Delete “${item.title}”?',
      item.deleteNote,
    )) {
      item.onDelete!();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [...actions, const SizedBox(width: 4)],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: onAdd,
      icon: const Icon(Icons.add),
      label: Text(addLabel),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              if (help.isNotEmpty) Help(help),
              if (above != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: above,
                ),
              for (final item in items)
                ListTile(
                  leading: item.leading,
                  selected: item.selected,
                  title: Text(item.title),
                  subtitle: item.subtitle.isEmpty
                      ? null
                      : Text(
                          item.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                  onTap: item.onTap,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ?item.trailing,
                      if (item.more.isNotEmpty || item.onDelete != null)
                        IconButton(
                          tooltip: 'Options for ${item.title}',
                          icon: const Icon(Icons.more_vert),
                          onPressed: () => showChoices(context, [
                            ...item.more,
                            if (item.onDelete != null)
                              (
                                icon: Icons.delete_outline,
                                name: 'Delete',
                                action: () => _delete(context, item),
                              ),
                          ]),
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

/// A quiet explanation above or below some settings.
class Help extends StatelessWidget {
  const Help(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        height: 1.4,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// A page to change something on, with Save at the top.
class EditorPage extends StatelessWidget {
  const EditorPage({
    required this.title,
    required this.onSave,
    required this.children,
    this.problem,
    super.key,
  });

  final String title;
  final VoidCallback onSave;
  final List<Widget> children;

  /// Why it can't be saved yet.
  final String? problem;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: FilledButton(onPressed: onSave, child: const Text('Save')),
        ),
      ],
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (problem case final problem?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      problem,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ...children,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// One labeled text box on an [EditorPage].
class EditBox extends StatelessWidget {
  const EditBox(
    this.label,
    this.box, {
    this.help,
    this.lines = 3,
    this.onChanged,
    super.key,
  });

  final String label;
  final TextEditingController box;
  final String? help;
  final int lines;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      controller: box,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 12,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: label,
        alignLabelWithHint: true,
        helperText: help,
        helperMaxLines: 4,
      ),
      onChanged: (_) => onChanged?.call(),
    ),
  );
}
