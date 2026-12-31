import 'package:flutter/material.dart';

import '../app_model.dart';
import '../widgets/items_page.dart';
import 'connect_screen.dart';

/// Every saved model, or the page to connect the first one.
Future<void> openModels(BuildContext context) =>
    AppScope.of(context).models.isEmpty
    ? openConnect(context)
    : Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const ModelsScreen()),
      );

class ModelsScreen extends StatelessWidget {
  const ModelsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ItemsPage(
      title: 'Models',
      help:
          'The marked one is used everywhere. A chat can use another one, '
          'from its settings.',
      addLabel: 'Connect a model',
      onAdd: () => openConnect(context),
      items: [
        for (final model in app.models)
          Item(
            title: model.model,
            subtitle: '${model.address}',
            leading: pickedMark(model.id == app.connection?.id),
            selected: model.id == app.connection?.id,
            onTap: () => tryToSave(context, () => app.useModel(model.id)),
            more: [
              (
                icon: Icons.edit_outlined,
                name: 'Change',
                action: () => openConnect(context, change: model),
              ),
            ],
            deleteNote:
                'Its key is removed from this device too. Chats that use it '
                'go on with the marked one.',
            onDelete: () => tryToSave(context, () => app.removeModel(model.id)),
          ),
      ],
    );
  }
}

/// Secure storage can refuse, and then nothing has changed.
Future<void> tryToSave(
  BuildContext context,
  Future<void> Function() save,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await save();
  } on Exception {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          "This device's secure storage didn't work, so nothing changed.",
        ),
      ),
    );
  }
}
