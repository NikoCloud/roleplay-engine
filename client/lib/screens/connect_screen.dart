import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';

/// Connects another model, or changes the saved one in [change].
Future<void> openConnect(BuildContext context, {ModelConnection? change}) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => ConnectScreen(change: change)),
    );

/// The one setup screen without AI, because nothing is connected yet.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({this.change, super.key});

  final ModelConnection? change;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _address = TextEditingController();
  final _key = TextEditingController();
  AppModel? _app;

  /// What is being done right now, or null.
  String? _busy;
  String? _problem;
  List<FoundServer> _servers = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_app != null) return;
    final app = _app = AppScope.of(context);
    if (widget.change case final now?) {
      _address.text = '${now.address}';
      _key.text = now.key;
    }
    _look('Looking on this device…', app.finder.onThisDevice, quiet: true);
  }

  @override
  void dispose() {
    _address.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _look(
    String what,
    Future<List<FoundServer>> Function() search, {
    bool quiet = false,
  }) async {
    _busy = what;
    if (!quiet) setState(() => _problem = null);
    List<FoundServer> found;
    try {
      found = await search();
    } on Exception {
      found = [];
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _servers = found;
      if (found.isEmpty && !quiet) {
        _problem =
            'No model server found. If one is running, enter its '
            'address.';
      }
    });
  }

  Future<void> _test() async {
    setState(() {
      _busy = 'Connecting…';
      _problem = null;
    });
    final key = _key.text.trim();
    try {
      final found = await _app!.client.connect(_address.text, key: key);
      if (!mounted) return;
      setState(() => _busy = null);
      await _choose(found, key);
    } on ModelException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = null;
        _problem = error.message;
      });
    }
  }

  Future<void> _choose(FoundServer server, String key) async {
    final model = server.models.length == 1
        ? server.models.single
        : await showDialog<String>(
            context: context,
            builder: (_) => _ModelPicker(models: server.models),
          );
    if (model == null || !mounted) return;
    try {
      await _app!.connect(
        ModelConnection(address: server.address, model: model, key: key),
        change: widget.change,
      );
    } on Exception {
      if (!mounted) return;
      setState(
        () => _problem =
            "This device's secure storage didn't work, so nothing was saved.",
      );
      return;
    }
    if (!mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final idle = _busy == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.change == null ? 'Connect a model' : 'Change this model',
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final server in _servers)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(
                        server.models.length == 1
                            ? server.models.single
                            : '${server.models.length} models',
                      ),
                      subtitle: Text(
                        '${server.address.host}:${server.address.port}',
                      ),
                      onTap: idle ? () => _choose(server, '') : null,
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: idle
                      ? () => _look(
                          'Looking on your network…',
                          _app!.finder.onLocalNetwork,
                        )
                      : null,
                  icon: const Icon(Icons.wifi_find),
                  label: const Text('Look on my network'),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _address,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Address',
                    hintText: '192.168.1.20:8080',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => idle ? _test() : null,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (name, address) in const [
                      ('OpenRouter', 'https://openrouter.ai/api/v1'),
                      ('OpenAI', 'https://api.openai.com/v1'),
                    ])
                      ActionChip(
                        label: Text(name),
                        onPressed: () => _address.text = address,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _key,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Key, if it needs one',
                    helperText: "Kept in this device's secure storage.",
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => idle ? _test() : null,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: idle ? _test : null,
                  child: Text(_busy ?? 'Connect'),
                ),
                if (_problem case final problem?) ...[
                  const SizedBox(height: 16),
                  Text(
                    problem,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Some services list hundreds of models, so this one can search.
class _ModelPicker extends StatefulWidget {
  const _ModelPicker({required this.models});

  final List<String> models;

  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final model in widget.models)
        if (model.toLowerCase().contains(_filter)) model,
    ];
    return AlertDialog(
      title: const Text('Pick a model'),
      content: SizedBox(
        width: 400,
        height: 400,
        child: Column(
          children: [
            if (widget.models.length > 8)
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search',
                ),
                onChanged: (value) =>
                    setState(() => _filter = value.trim().toLowerCase()),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, index) => ListTile(
                  title: Text(shown[index]),
                  onTap: () => Navigator.pop(context, shown[index]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
