import 'dart:typed_data';

import 'package:engine/engine.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/common.dart';
import '../widgets/items_page.dart';

/// Makes a new character, or changes the one with [id].
Future<void> openEditor(BuildContext context, {int? id}) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => CharacterEditor(id: id)),
);

class CharacterEditor extends StatefulWidget {
  const CharacterEditor({this.id, super.key});

  final int? id;

  @override
  State<CharacterEditor> createState() => _CharacterEditorState();
}

class _CharacterEditorState extends State<CharacterEditor> {
  CharacterCard? _from;
  Uint8List? _art;
  bool _ready = false;
  bool _changed = false;
  String? _problem;

  final _name = TextEditingController();
  final _description = TextEditingController();
  final _personality = TextEditingController();
  final _scenario = TextEditingController();
  final _first = TextEditingController();
  final _examples = TextEditingController();
  final _others = <TextEditingController>[];
  final _tags = TextEditingController();
  final _system = TextEditingController();
  final _last = TextEditingController();
  final _creator = TextEditingController();
  final _creatorNotes = TextEditingController();
  final _version = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    if (widget.id case final id?) {
      final card = _from = AppScope.of(context).card(id);
      _name.text = card.name;
      _description.text = card.description;
      _personality.text = card.personality;
      _scenario.text = card.scenario;
      _first.text = card.firstMessage;
      _examples.text = card.exampleMessages;
      for (final opening in card.otherOpenings) {
        _others.add(TextEditingController(text: opening));
      }
      _tags.text = card.tags.join(', ');
      _system.text = card.systemPrompt;
      _last.text = card.lastInstructions;
      _creator.text = card.creator;
      _creatorNotes.text = card.creatorNotes;
      _version.text = card.version;
    }
  }

  @override
  void dispose() {
    for (final box in [
      _name,
      _description,
      _personality,
      _scenario,
      _first,
      _examples,
      ..._others,
      _tags,
      _system,
      _last,
      _creator,
      _creatorNotes,
      _version,
    ]) {
      box.dispose();
    }
    super.dispose();
  }

  Future<void> _pickArt() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Pictures',
            extensions: ['png', 'jpg', 'jpeg', 'webp'],
            mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
          ),
        ],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _art = bytes;
        _changed = true;
      });
    } on Exception {
      if (mounted) {
        setState(() => _problem = "That picture couldn't be opened.");
      }
    }
  }

  void _save() {
    final app = AppScope.of(context);
    final CharacterCard card;
    try {
      card = CharacterCard.write(
        from: _from,
        art: _art,
        name: _name.text,
        description: _description.text.trim(),
        personality: _personality.text.trim(),
        scenario: _scenario.text.trim(),
        firstMessage: _first.text.trim(),
        exampleMessages: _examples.text.trim(),
        otherOpenings: [
          for (final opening in _others)
            if (opening.text.trim().isNotEmpty) opening.text.trim(),
        ],
        tags: [
          for (final tag in _tags.text.split(','))
            if (tag.trim().isNotEmpty) tag.trim(),
        ],
        systemPrompt: _system.text.trim(),
        lastInstructions: _last.text.trim(),
        creator: _creator.text.trim(),
        creatorNotes: _creatorNotes.text.trim(),
        version: _version.text.trim(),
      );
    } on CardException catch (error) {
      setState(
        () => _problem = _name.text.trim().isEmpty
            ? 'Give them a name first.'
            : error.message,
      );
      return;
    }
    if (widget.id case final id?) {
      app.changeCharacter(id, card);
    } else {
      app.addCharacter(card);
    }
    setState(() => _changed = false);
    // Lets the "leave without saving" check see that there's nothing to lose.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  Widget _box(
    String label,
    TextEditingController box, {
    String? help,
    int lines = 3,
  }) => EditBox(
    label,
    box,
    help: help,
    lines: lines,
    onChanged: () {
      if (!_changed) setState(() => _changed = true);
    },
  );

  @override
  Widget build(BuildContext context) {
    final art = _art ?? _from?.art;
    final locked = _from?.ageStatus.locked ?? false;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (left, _) async {
        if (left) return;
        final page = Navigator.of(context);
        if (await confirmDelete(
          context,
          'Leave without saving?',
          'Your changes will be lost.',
          action: 'Leave',
        )) {
          page.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_from == null ? 'New character' : 'Edit character'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(onPressed: _save, child: const Text('Save')),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_problem case final problem?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          problem,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        if (art != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 16),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.memory(
                                art,
                                width: 84,
                                height: 120,
                                cacheWidth: 300,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const SizedBox(),
                              ),
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: _pickArt,
                          icon: const Icon(Icons.image_outlined),
                          label: Text(
                            art == null ? 'Add a picture' : 'Change picture',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _box('Name', _name, lines: 1),
                    _box(
                      'Who they are',
                      _description,
                      lines: 5,
                      help: locked
                          ? 'This character is age-locked, and editing '
                                "can't change that."
                          : 'Say their age. Romance only works for characters '
                                'whose card clearly says they are adults, and '
                                'once saved without that, it stays off.',
                    ),
                    _box('Personality', _personality),
                    _box('The situation', _scenario),
                    _box(
                      'Their first message',
                      _first,
                      help:
                          'Write it any way you like. Your model sorts it into '
                          'speech, actions and thoughts.',
                    ),
                    _box('Examples of how they talk', _examples),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      shape: const Border(),
                      title: const Text('Other openings'),
                      subtitle: Text(switch (_others.length) {
                        0 => 'More ways for a story to start',
                        final count => '$count',
                      }),
                      children: [
                        const SizedBox(height: 8),
                        for (final (index, opening) in _others.indexed)
                          Row(
                            key: ObjectKey(opening),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _box('Opening ${index + 2}', opening),
                              ),
                              IconButton(
                                tooltip: 'Remove opening ${index + 2}',
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(() {
                                  // Its text box is still on the screen.
                                  final gone = _others.removeAt(index);
                                  WidgetsBinding.instance.addPostFrameCallback(
                                    (_) => gone.dispose(),
                                  );
                                  _changed = true;
                                }),
                              ),
                            ],
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => setState(
                              () => _others.add(TextEditingController()),
                            ),
                            icon: const Icon(Icons.add),
                            label: const Text('Add an opening'),
                          ),
                        ),
                      ],
                    ),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      shape: const Border(),
                      title: const Text('Instructions and details'),
                      subtitle: const Text('For the model, and about the card'),
                      children: [
                        const SizedBox(height: 8),
                        _box(
                          'Instructions for the model',
                          _system,
                          help:
                              "Sent with every reply, next to the app's own. "
                              "They can't change the app's limits.",
                        ),
                        _box('More instructions', _last),
                        _box('Tags, with commas', _tags, lines: 1),
                        _box(
                          "The maker's notes",
                          _creatorNotes,
                          help: 'Only for people. The model never sees them.',
                        ),
                        _box('Made by', _creator, lines: 1),
                        _box('Version', _version, lines: 1),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
