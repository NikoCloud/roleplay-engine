import 'package:flutter/material.dart';

import '../app_model.dart';
import 'connect_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final connection = app.connection;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        ListTile(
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
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextFormField(
            initialValue: app.userName,
            decoration: const InputDecoration(
              labelText: 'Your name in stories',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => app.userName = value,
          ),
        ),
      ],
    );
  }
}
