import 'package:flutter/material.dart';

import 'app_model.dart';
import 'look.dart';
import 'shell.dart';

class RoleplayApp extends StatefulWidget {
  const RoleplayApp({required this.model, super.key});

  final AppModel model;

  /// Carries on with another [model], from the first screen.
  static void restart(BuildContext context, AppModel model) =>
      context.findAncestorStateOfType<_RoleplayAppState>()!._use(model);

  @override
  State<RoleplayApp> createState() => _RoleplayAppState();
}

class _RoleplayAppState extends State<RoleplayApp> {
  late AppModel _model = widget.model;

  void _use(AppModel model) => setState(() => _model = model);

  @override
  Widget build(BuildContext context) {
    return AppScope(
      key: ObjectKey(_model),
      model: _model,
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
