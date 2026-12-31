import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/common.dart';
import 'connect_screen.dart';
import 'personas_screen.dart';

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
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const Icon(Icons.memory),
              title: const Text('Model'),
              subtitle: Text(
                connection == null
                    ? 'Not connected'
                    : '${connection.model}\n${connection.address}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openConnect(context),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const Icon(Icons.person_outline),
              title: const Text('Personas'),
              subtitle: Text(
                app.persona.name.isEmpty
                    ? 'Tell characters who you are'
                    : 'You are ${app.persona.name}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPersonas(context),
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
            const _Heading('Replies'),
            const ReplyControls(),
          ],
        ),
      ),
    );
  }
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(widget.label)),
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

class ReplyControls extends StatelessWidget {
  const ReplyControls({super.key});

  static const _lengths = <int?>[null, 150, 300, 600, 1200, 2400];
  static const _memory = [4000, 8000, 12000, 24000, 48000, 96000];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final now = app.replies;
    void save({double? temperature, int? maxTokens, int? contextTokens}) =>
        app.replies = ReplySettings(
          temperature: temperature,
          maxTokens: maxTokens,
          contextTokens: contextTokens ?? now.contextTokens,
        );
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
          title: const Text('Remember earlier chats'),
          subtitle: const Text(
            'A new chat carries on from the last one with that character. '
            'Each chat can change that in its own menu.',
          ),
          value: app.remembersEarlier,
          onChanged: (value) => app.remembersEarlier = value,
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
        SettingSlider(
          label: 'Creativity',
          // The far left leaves it to the server.
          value: now.temperature ?? 0,
          min: 0,
          max: 2,
          steps: 20,
          say: (value) =>
              value == 0 ? 'Server decides' : value.toStringAsFixed(1),
          onDone: (value) => save(
            temperature: value == 0
                ? null
                : double.parse(value.toStringAsFixed(1)),
            maxTokens: now.maxTokens,
          ),
        ),
        SettingSlider(
          label: 'Longest reply',
          value: _lengths.indexOf(now.maxTokens).toDouble(),
          min: 0,
          max: _lengths.length - 1,
          steps: _lengths.length - 1,
          say: (value) => switch (_lengths[value.round()]) {
            null => 'No limit',
            final tokens => 'About ${tokens * 3 ~/ 4} words',
          },
          onDone: (value) => save(
            temperature: now.temperature,
            maxTokens: _lengths[value.round()],
          ),
        ),
        SettingSlider(
          label: 'How far back they remember',
          value: _memory.indexOf(now.contextTokens).toDouble(),
          min: 0,
          max: _memory.length - 1,
          steps: _memory.length - 1,
          say: (value) =>
              'About ${_memory[value.round()] * 3 ~/ 4000} thousand words',
          onDone: (value) => save(
            temperature: now.temperature,
            maxTokens: now.maxTokens,
            contextTokens: _memory[value.round()],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Some models think before they answer, and that counts toward the '
            'longest reply. If replies come back empty, raise it.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
