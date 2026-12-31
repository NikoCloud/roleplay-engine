import 'package:flutter/material.dart';

import 'app_model.dart';
import 'look.dart';
import 'shell.dart';

class ReciprocalApp extends StatefulWidget {
  const ReciprocalApp({required this.model, super.key});

  final AppModel model;

  /// Carries on with another [model], from the first screen.
  static void restart(BuildContext context, AppModel model) =>
      context.findAncestorStateOfType<_ReciprocalAppState>()!._use(model);

  @override
  State<ReciprocalApp> createState() => _ReciprocalAppState();
}

class _ReciprocalAppState extends State<ReciprocalApp> {
  late AppModel _model = widget.model;

  void _use(AppModel model) => setState(() => _model = model);

  @override
  Widget build(BuildContext context) {
    return AppScope(
      key: ObjectKey(_model),
      model: _model,
      child: Builder(
        builder: (context) => MaterialApp(
          title: 'ReciProcal',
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
