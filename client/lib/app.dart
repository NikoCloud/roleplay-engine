import 'package:flutter/material.dart';

import 'app_model.dart';
import 'shell.dart';

class RoleplayApp extends StatelessWidget {
  const RoleplayApp({required this.model, super.key});

  final AppModel model;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      model: model,
      // Stock colors until the app has its own look.
      child: MaterialApp(
        title: 'Roleplay Engine',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(),
        darkTheme: ThemeData.dark(),
        home: const AppShell(),
      ),
    );
  }
}
