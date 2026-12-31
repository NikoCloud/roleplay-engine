import 'package:flutter/material.dart';

import 'app_model.dart';
import 'look.dart';
import 'shell.dart';

class RoleplayApp extends StatelessWidget {
  const RoleplayApp({required this.model, super.key});

  final AppModel model;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      model: model,
      child: Builder(
        builder: (context) => MaterialApp(
          title: 'Roleplay Engine',
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.light),
          darkTheme: appTheme(Brightness.dark),
          themeMode: AppScope.of(context).look.mode,
          home: const AppShell(),
        ),
      ),
    );
  }
}
