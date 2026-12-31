import 'package:engine/engine.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'app_model.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final folder = await getApplicationSupportDirectory();
  final model = AppModel(
    store: StoryStore.open(p.join(folder.path, 'stories.db')),
    vault: const SystemVault(),
  );
  await model.load();
  runApp(ReciprocalApp(model: model));
}
