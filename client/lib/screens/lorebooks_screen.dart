import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../files.dart';
import '../widgets/common.dart';
import '../widgets/items_page.dart';

/// Every lorebook, with the card's own first when there's a [character].
Future<void> openLorebooks(BuildContext context, {int? character}) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LorebooksScreen(character: character),
      ),
    );

class LorebooksScreen extends StatelessWidget {
  const LorebooksScreen({this.character, super.key});

  final int? character;

  /// A new book is used where it was made, or everywhere.
  void _add(BuildContext context, AppModel app, LoreBook book) =>
      app.addLorebook(book, character: character);

  Future<void> _new(BuildContext context, AppModel app) async {
    final name = await askForText(
      context,
      title: 'Name this lorebook',
      value: '',
      hint: 'For example: the northern kingdoms',
    );
    if (name == null || name.isEmpty) return;
    if (context.mounted) _add(context, app, LoreBook(name: name));
  }

  Future<void> _import(BuildContext context, AppModel app) async {
    final messenger = ScaffoldMessenger.of(context);
    for (final file in await pickFiles(
      context,
      label: 'Lorebooks',
      endings: ['json'],
      types: ['application/json', 'application/octet-stream'],
      several: true,
    )) {
      final book = LoreBook.read(
        jsonOf(file.bytes),
        name: file.name.replaceAll(RegExp(r'\.json$'), ''),
      );
      if (book == null) {
        messenger.showSnackBar(
          SnackBar(content: Text("${file.name} isn't a lorebook.")),
        );
      } else if (context.mounted) {
        _add(context, app, book);
      }
    }
  }

  String _use(AppModel app, LoreBookInfo info) {
    if (info.everyone) return 'used with everyone';
    final names = [
      for (final who in app.store.characters())
        if (info.characters.contains(who.id)) who.name,
    ];
    return names.isEmpty ? 'not used' : 'used with ${names.join(', ')}';
  }

  static String _count(LoreBook book) =>
      '${book.entries.length} ${book.entries.length == 1 ? 'entry' : 'entries'}';

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    void open(int? book) => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LorebookPage(id: book, character: character),
      ),
    );
    return ItemsPage(
      title: 'Lorebooks',
      help:
          'Facts about a world that the model is told when they come up. '
          'World Info files work too.',
      addLabel: 'New lorebook',
      onAdd: () => _new(context, app),
      actions: [
        IconButton(
          tooltip: 'Import lorebooks',
          icon: const Icon(Icons.file_open_outlined),
          onPressed: () => _import(context, app),
        ),
      ],
      items: [
        if (character case final id?)
          Item(
            title: "On ${app.card(id).name}'s card",
            subtitle: _count(app.card(id).book),
            leading: const Icon(Icons.badge_outlined),
            onTap: () => open(null),
          ),
        for (final info in app.lorebooks)
          Item(
            title: info.book.name,
            subtitle: '${_count(info.book)}, ${_use(app, info)}',
            leading: const Icon(Icons.menu_book_outlined),
            onTap: () => open(info.id),
            more: [
              (
                icon: Icons.people_outline,
                name: 'Who it is used with',
                action: () => showDialog<void>(
                  context: context,
                  builder: (_) => _UseDialog(info),
                ),
              ),
              (
                icon: Icons.edit_outlined,
                name: 'Rename',
                action: () async {
                  final name = await askForText(
                    context,
                    title: 'Name this lorebook',
                    value: info.book.name,
                  );
                  if (name == null || name.isEmpty) return;
                  app.changeLorebook(
                    info.id,
                    LoreBook(name: name, entries: info.book.entries),
                  );
                },
              ),
              (
                icon: Icons.save_alt,
                name: 'Save to a file',
                action: () =>
                    shareJson(context, info.book.name, info.book.toWorldInfo()),
              ),
            ],
            onDelete: () => app.deleteLorebook(info.id),
          ),
      ],
    );
  }
}

class _UseDialog extends StatefulWidget {
  const _UseDialog(this.info);

  final LoreBookInfo info;

  @override
  State<_UseDialog> createState() => _UseDialogState();
}

class _UseDialogState extends State<_UseDialog> {
  late bool _everyone = widget.info.everyone;
  late final _who = {...widget.info.characters};

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AlertDialog(
      title: const Text('Used with'),
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            SwitchListTile(
              title: const Text('Everyone'),
              value: _everyone,
              onChanged: (value) => setState(() => _everyone = value),
            ),
            if (!_everyone)
              for (final info in app.store.characters())
                CheckboxListTile(
                  title: Text(info.name),
                  value: _who.contains(info.id),
                  onChanged: (value) => setState(
                    () => value! ? _who.add(info.id) : _who.remove(info.id),
                  ),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            app.useLorebook(widget.info.id, everyone: _everyone, who: _who);
            Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// The entries of one book, or of the [character]'s card when [id] is null.
class LorebookPage extends StatefulWidget {
  const LorebookPage({required this.id, this.character, super.key});

  final int? id;
  final int? character;

  @override
  State<LorebookPage> createState() => _LorebookPageState();
}

class _LorebookPageState extends State<LorebookPage> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final book = widget.id == null
        ? app.card(widget.character!).book
        : app.lorebooks
                  .where((info) => info.id == widget.id)
                  .firstOrNull
                  ?.book ??
              const LoreBook();
    void save(List<Map<String, Object?>> entries) {
      final changed = LoreBook(name: book.name, entries: entries);
      final messenger = ScaffoldMessenger.of(context);
      try {
        widget.id == null
            ? app.changeCharacter(
                widget.character!,
                CharacterCard.write(
                  from: app.card(widget.character!),
                  lore: changed,
                ),
              )
            : app.changeLorebook(widget.id!, changed);
      } on CardException catch (error) {
        messenger.showSnackBar(SnackBar(content: Text(error.message)));
      }
    }

    Future<void> edit(int? index) async {
      final entry = await Navigator.push(
        context,
        MaterialPageRoute<Map<String, Object?>>(
          builder: (_) =>
              EntryEditor(from: index == null ? const {} : book.entries[index]),
        ),
      );
      if (entry == null) return;
      final entries = [...book.entries];
      index == null ? entries.add(entry) : entries[index] = entry;
      save(entries);
    }

    return ItemsPage(
      title: widget.id == null
          ? "${app.card(widget.character!).name}'s lore"
          : book.name,
      addLabel: 'New entry',
      onAdd: () => edit(null),
      above: book.entries.length < 8
          ? null
          : TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Find an entry',
              ),
              onChanged: (value) =>
                  setState(() => _search = value.trim().toLowerCase()),
            ),
      items: [
        for (final (index, entry) in book.entries.indexed)
          if ('$entry'.toLowerCase().contains(_search))
            Item(
              title: entryName(entry),
              subtitle: entry['constant'] == true
                  ? 'Always'
                  : entry['use_regex'] == true
                  ? "Uses patterns, which don't work here"
                  : _words(entry['keys']),
              trailing: Switch(
                value: entry['enabled'] != false,
                onChanged: (value) => save(
                  [...book.entries]..[index] = {...entry, 'enabled': value},
                ),
              ),
              onTap: () => edit(index),
              onDelete: () => save([...book.entries]..removeAt(index)),
            ),
      ],
    );
  }
}

String _words(Object? list) =>
    list is List ? list.whereType<String>().join(', ') : '';

String entryName(Map<String, Object?> entry) =>
    [
      entry['name'],
      entry['comment'],
      _words(entry['keys']),
    ].whereType<String>().where((name) => name.trim().isNotEmpty).firstOrNull ??
    'No name yet';

class EntryEditor extends StatefulWidget {
  const EntryEditor({required this.from, super.key});

  final Map<String, Object?> from;

  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> {
  late final _name = TextEditingController(
    text: widget.from.isEmpty ? '' : entryName(widget.from),
  );
  late final _keys = TextEditingController(text: _words(widget.from['keys']));
  late final _content = TextEditingController(
    text: widget.from['content'] as String? ?? '',
  );
  late final _also = TextEditingController(
    text: _words(widget.from['secondary_keys']),
  );
  late final _order = TextEditingController(
    text: '${widget.from['insertion_order'] ?? 100}',
  );
  late bool _always = widget.from['constant'] == true;
  late bool _case = widget.from['case_sensitive'] == true;

  @override
  void dispose() {
    for (final box in [_name, _keys, _content, _also, _order]) {
      box.dispose();
    }
    super.dispose();
  }

  void _save() {
    List<String> list(TextEditingController box) => [
      for (final word in box.text.split(','))
        if (word.trim().isNotEmpty) word.trim(),
    ];
    final name = _name.text.trim();
    Navigator.pop(context, {
      'enabled': true,
      'extensions': <String, Object?>{},
      ...widget.from,
      'name': name,
      'comment': name,
      'keys': list(_keys),
      'secondary_keys': list(_also),
      'selective': list(_also).isNotEmpty,
      'content': _content.text.trim(),
      'constant': _always,
      'case_sensitive': _case,
      'insertion_order': int.tryParse(_order.text.trim()) ?? 100,
      // The words above are used now, not a pattern.
      if (_words(widget.from['keys']) != _keys.text) 'use_regex': false,
    });
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    title: widget.from.isEmpty ? 'New entry' : 'Edit entry',
    onSave: _save,
    children: [
      EditBox('Name', _name, lines: 1),
      EditBox('What is true', _content, lines: 5),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Always tell the model'),
        subtitle: const Text('Otherwise only when one of the words comes up.'),
        value: _always,
        onChanged: (value) => setState(() => _always = value),
      ),
      if (!_always)
        EditBox('Words that bring it up, with commas', _keys, lines: 1),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        title: const Text('More'),
        children: [
          const SizedBox(height: 8),
          EditBox('Only if one of these comes up too', _also, lines: 1),
          EditBox(
            'Order',
            _order,
            lines: 1,
            help: 'Higher numbers come later, where the model minds them more.',
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Capital letters matter'),
            value: _case,
            onChanged: (value) => setState(() => _case = value),
          ),
        ],
      ),
    ],
  );
}
