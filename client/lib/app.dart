import 'package:flutter/material.dart';

import 'shell.dart';

class RoleplayApp extends StatelessWidget {
  const RoleplayApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Stock colors until the app has its own look.
    return MaterialApp(
      title: 'Roleplay Engine',
      theme: ThemeData(),
      darkTheme: ThemeData.dark(),
      home: const AppShell(),
    );
  }
}
