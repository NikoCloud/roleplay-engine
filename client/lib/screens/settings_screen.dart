import 'dart:math';

import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/common.dart';
import '../widgets/items_page.dart';
import 'lorebooks_screen.dart';
import 'models_screen.dart';
import 'personas_screen.dart';
import 'presets_screen.dart';
import 'quick_buttons_screen.dart';
import 'rules_screen.dart';
import 'stats_screen.dart';
import 'storage_screen.dart';
import 'themes_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final connection = app.connection;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const ScreenTitle('Settings'),
            _Link(
              Icons.memory,
              'Models',
              connection == null
                  ? 'Not connected'
                  : app.models.length == 1
                  ? connection.model
                  : '${connection.model}, and ${app.models.length - 1} more',
              () => openModels(context),
            ),
            _Link(
              Icons.person_outline,
              'Personas',
              app.persona.name.isEmpty
                  ? 'Tell characters who you are'
                  : 'You are ${app.persona.name}',
              () => openPersonas(context),
            ),
            _Link(
              Icons.menu_book_outlined,
              'Lorebooks',
              _count(app.lorebooks, 'Facts about your worlds'),
              () => openLorebooks(context),
            ),
            _Link(
              Icons.edit_note,
              'Presets',
              app.preset?.name ?? 'Your own way of writing',
              () => openPresets(context),
            ),
            _Link(
              Icons.find_replace,
              'Text rules',
              _count(app.rules, 'Find and replace in chats'),
              () => openRules(context),
            ),
            _Link(
              Icons.smart_button_outlined,
              'Quick buttons',
              _count(app.quickButtons, 'For what you write often'),
              () => openQuickButtons(context),
            ),
            const _Heading('Appearance'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ],
                selected: {app.look.mode},
                onSelectionChanged: (picked) =>
                    app.look = app.look.copyWith(mode: picked.single),
              ),
            ),
            const SizedBox(height: 12),
            const LookControls(),
            _Link(
              Icons.palette_outlined,
              'Chat themes',
              app.theme.name,
              () => openThemes(context),
            ),
            const _Heading('Replies'),
            ReplyControls(
              now: app.replies,
              onChange: (value) => app.replies = value,
            ),
            const ModelJobControls(),
            const _Heading('Your stories'),
            _Link(
              Icons.inventory_2_outlined,
              'Backup and storage',
              'Keep a copy of everything, or make room',
              () => openStorage(context),
            ),
            _Link(
              Icons.insights,
              'Statistics',
              'What you wrote together',
              () => openStats(context),
            ),
          ],
        ),
      ),
    );
  }
}

String _count(List<Object?> list, String none) =>
    list.isEmpty ? none : '${list.length} saved';

/// A line that opens another page.
class _Link extends StatelessWidget {
  const _Link(this.icon, this.title, this.now, this.open);

  final IconData icon;
  final String title;
  final String now;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(now, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: const Icon(Icons.chevron_right),
    onTap: open,
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

/// One slider that only saves when it's let go.
class SettingSlider extends StatefulWidget {
  const SettingSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.steps,
    required this.say,
    required this.onDone,
    super.key,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int steps;
  final String Function(double) say;
  final ValueChanged<double> onDone;

  @override
  State<SettingSlider> createState() => _SettingSliderState();
}

class _SettingSliderState extends State<SettingSlider> {
  double? _moving;

  @override
  Widget build(BuildContext context) {
    final value = _moving ?? widget.value;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // On two lines when both don't fit on one.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(widget.label),
              Text(
                widget.say(value),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          Slider(
            padding: const EdgeInsets.symmetric(vertical: 14),
            value: value.clamp(widget.min, widget.max),
            min: widget.min,
            max: widget.max,
            divisions: widget.steps,
            semanticFormatterCallback: widget.say,
            onChanged: (value) => setState(() => _moving = value),
            onChangeEnd: (value) {
              widget.onDone(value);
              setState(() => _moving = null);
            },
          ),
        ],
      ),
    );
  }
}

class LookControls extends StatelessWidget {
  const LookControls({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final look = app.look;
    return Column(
      children: [
        SettingSlider(
          label: 'Story text size',
          value: look.storySize,
          min: 13,
          max: 28,
          steps: 15,
          say: (value) => '${value.round()}',
          onDone: (value) => app.look = look.copyWith(storySize: value),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text('Character behind the chat'),
          value: look.showArt,
          onChanged: (value) => app.look = look.copyWith(showArt: value),
        ),
        if (look.showArt)
          SettingSlider(
            label: 'Darken the picture',
            value: look.dim,
            min: 0,
            max: 0.8,
            steps: 16,
            say: (value) => '${(value * 100).round()}%',
            onDone: (value) => app.look = look.copyWith(dim: value),
          ),
      ],
    );
  }
}

/// What the model does besides writing, for every chat.
class ModelJobControls extends StatelessWidget {
  const ModelJobControls({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Column(
      children: [
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text('Keep track of the story'),
          subtitle: const Text(
            'After each reply, the model notes places, clothes, things and '
            'feelings, and moments worth remembering. That is three more '
            'short requests per reply.',
          ),
          value: app.keepsTrack,
          onChanged: (value) => app.keepsTrack = value,
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text('Read new cards right away'),
          subtitle: const Text(
            'The model sorts each imported card into a character sheet, in '
            'about 20 short requests.',
          ),
          value: app.readsNewCards,
          onChanged: (value) => app.readsNewCards = value,
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text("Show the model's thinking"),
          subtitle: const Text(
            'Some models think before they answer. This lets you open it '
            'above a reply.',
          ),
          value: app.look.showThinking,
          onChanged: (value) =>
              app.look = app.look.copyWith(showThinking: value),
        ),
      ],
    );
  }
}

/// How replies are written.
class ReplyControls extends StatelessWidget {
  const ReplyControls({required this.now, required this.onChange, super.key});

  final ReplySettings now;
  final ValueChanged<ReplySettings> onChange;

  static const _lengths = <int?>[null, 150, 300, 600, 1200, 2400];
  static const _memory = [4000, 8000, 12000, 24000, 48000, 96000];

  /// The place of [value] among [steps], or of the nearest one below it.
  static double _at(List<int?> steps, int? value) => value == null
      ? 0
      : max(0, steps.lastIndexWhere((step) => (step ?? 0) <= value)).toDouble();

  /// A slider whose far left leaves it to the server.
  Widget _dial(
    String name,
    String label,
    num? value,
    double max,
    int steps, {
    double min = 0,
    int digits = 2,
  }) => SettingSlider(
    label: label,
    value: value?.toDouble() ?? min,
    min: min,
    max: max,
    steps: steps,
    say: (value) =>
        value == min ? 'Server decides' : value.toStringAsFixed(digits),
    onDone: (value) => onChange(
      now.having(
        name,
        value == min ? null : num.parse(value.toStringAsFixed(digits)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _dial('temperature', 'Creativity', now.temperature, 2, 20, digits: 1),
      SettingSlider(
        label: 'Longest reply',
        value: _at(_lengths, now.maxTokens),
        min: 0,
        max: _lengths.length - 1,
        steps: _lengths.length - 1,
        say: (value) => switch (_lengths[value.round()]) {
          null => 'No limit',
          final tokens => 'About ${tokens * 3 ~/ 4} words',
        },
        onDone: (value) =>
            onChange(now.having('maxTokens', _lengths[value.round()])),
      ),
      SettingSlider(
        label: 'How far back they remember',
        value: _at(_memory, now.contextTokens),
        min: 0,
        max: _memory.length - 1,
        steps: _memory.length - 1,
        say: (value) =>
            'About ${_memory[value.round()] * 3 ~/ 4000} thousand words',
        onDone: (value) =>
            onChange(now.having('contextTokens', _memory[value.round()])),
      ),
      const Help(
        'Some models think before they answer, and that counts toward the '
        'longest reply. If replies come back empty, raise it.',
      ),
      ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 20),
        shape: const Border(),
        title: const Text('Fine-tuning'),
        subtitle: Text(now.hasExtras ? 'Changed' : 'The server decides'),
        children: [
          _dial('topP', 'Top-P', now.topP, 1, 20),
          _dial('topK', 'Top-K', now.topK, 200, 40, digits: 0),
          _dial('minP', 'Min-P', now.minP, 0.5, 50),
          _dial(
            'repeatPenalty',
            'Repeat penalty',
            now.repeatPenalty,
            1.5,
            50,
            min: 1,
          ),
          const Help(
            'Top-P, Top-K and Min-P leave out unlikely words. The repeat '
            "penalty keeps a model from saying the same things. Some services "
            "don't know all of them.",
          ),
        ],
      ),
    ],
  );
}
