import 'package:flutter/material.dart';

import 'app_model.dart';
import 'screens/characters_screen.dart';
import 'screens/chats_screen.dart';
import 'screens/connect_screen.dart';
import 'screens/settings_screen.dart';

/// Windows at least this wide get the side rail instead of the bottom bar.
const double wideLayoutWidth = 600;

const _places = [
  (label: 'Chats', icon: Icons.chat_bubble_outline, active: Icons.chat_bubble),
  (label: 'Characters', icon: Icons.people_outline, active: Icons.people),
  (label: 'Settings', icon: Icons.settings_outlined, active: Icons.settings),
];

/// The frame around every main screen: bottom bar on a phone, rail when wide.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  // Keeps each screen's state when the layout switches between bar and rail.
  final _screensKey = GlobalKey();
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = AppScope.of(context);
      final news = app.news;
      if (news == null) return;
      app.news = null;
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: SingleChildScrollView(child: Text(news)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    });
  }

  void _open(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= wideLayoutWidth;
    final screens = IndexedStack(
      key: _screensKey,
      index: _index,
      children: [
        ChatsScreen(
          onConnect: () => openConnect(context),
          onCharacters: () => _open(1),
        ),
        const CharactersScreen(),
        const SettingsScreen(),
      ],
    );

    return Scaffold(
      body: SafeArea(
        bottom: wide,
        child: wide
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: _index,
                    onDestinationSelected: _open,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final place in _places)
                        NavigationRailDestination(
                          icon: Icon(place.icon),
                          selectedIcon: Icon(place.active),
                          label: Text(place.label),
                        ),
                    ],
                  ),
                  Expanded(child: screens),
                ],
              )
            : screens,
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _open,
              destinations: [
                for (final place in _places)
                  NavigationDestination(
                    icon: Icon(place.icon),
                    selectedIcon: Icon(place.active),
                    label: place.label,
                  ),
              ],
            ),
    );
  }
}
