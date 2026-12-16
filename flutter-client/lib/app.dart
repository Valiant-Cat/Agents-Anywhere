import 'dart:async';

import 'package:flutter/material.dart';

import 'core/app_controller.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/auth_screen.dart';
import 'features/home/home_shell.dart';

class AgentsAnywhereApp extends StatefulWidget {
  const AgentsAnywhereApp({super.key});

  @override
  State<AgentsAnywhereApp> createState() => _AgentsAnywhereAppState();
}

class _AgentsAnywhereAppState extends State<AgentsAnywhereApp> {
  late final AppController _app;
  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _app = AppController();
    unawaited(_app.initialize());
  }

  @override
  void dispose() {
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Agents Anywhere',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: _themeMode,
      builder: (context, child) {
        return MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.85,
          maxScaleFactor: 1.35,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: AnimatedBuilder(
        animation: _app,
        builder: (context, _) {
          return switch (_app.bootState) {
            AppBootState.restoring => const _LaunchScreen(),
            AppBootState.signedOut => AuthScreen(controller: _app),
            AppBootState.signedIn => HomeShell(
              app: _app,
              themeMode: _themeMode,
              onThemeModeChanged: (value) => setState(() => _themeMode = value),
            ),
          };
        },
      ),
    );
  }
}

class _LaunchScreen extends StatelessWidget {
  const _LaunchScreen();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: palette.strongFill,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Center(
                child: Text(
                  'AA',
                  style: TextStyle(
                    color: palette.strongForeground,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Agents Anywhere',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: palette.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
