import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../dashboard/sessions_screen.dart';
import '../devices/devices_screen.dart';
import '../settings/settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.app,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final AppController app;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final screens = <Widget>[
      SessionsScreen(app: widget.app),
      DevicesScreen(app: widget.app),
      SettingsScreen(
        app: widget.app,
        themeMode: widget.themeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
      ),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.background.withValues(alpha: 0.97),
          border: Border(top: BorderSide(color: palette.stroke)),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (value) => setState(() => _index = value),
            destinations: const <NavigationDestination>[
              NavigationDestination(
                icon: Icon(LucideIcons.messagesSquare),
                selectedIcon: Icon(LucideIcons.messagesSquare),
                label: '会话',
              ),
              NavigationDestination(
                icon: Icon(LucideIcons.monitor),
                selectedIcon: Icon(LucideIcons.monitor),
                label: '设备',
              ),
              NavigationDestination(
                icon: Icon(LucideIcons.settings),
                selectedIcon: Icon(LucideIcons.settings),
                label: '设置',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
