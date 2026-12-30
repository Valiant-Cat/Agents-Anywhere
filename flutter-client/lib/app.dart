import 'dart:async';

import 'package:flutter/material.dart';

import 'core/app_controller.dart';
import 'core/config.dart';
import 'core/models.dart';
import 'core/network/api_client.dart';
import 'core/storage/credential_store.dart';
import 'core/storage/announcement_read_store.dart';
import 'core/theme/app_theme.dart';
import 'features/announcement/announcement_sheet.dart';
import 'features/auth/auth_screen.dart';
import 'features/home/home_shell.dart';
import 'widgets/app_symbol.dart';

class AgentsAnywhereApp extends StatefulWidget {
  const AgentsAnywhereApp({super.key});

  @override
  State<AgentsAnywhereApp> createState() => _AgentsAnywhereAppState();
}

class _AgentsAnywhereAppState extends State<AgentsAnywhereApp>
    with WidgetsBindingObserver {
  late final AppController _app;
  late final AppPreferences _preferences;
  late final AnnouncementReadStore _announcementReadStore;
  late final _AnnouncementNavigatorObserver _announcementObserver;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  ThemeMode _themeMode = ThemeMode.system;
  PublicAnnouncement? _pendingAnnouncement;
  String? _pendingAnnouncementServer;
  String? _announcementTarget;
  DateTime? _lastAnnouncementCheck;
  bool _checkingAnnouncement = false;
  bool _showingAnnouncement = false;
  bool _appIsActive = true;

  @override
  void initState() {
    super.initState();
    _app = AppController();
    _preferences = AppPreferences();
    _announcementReadStore = AnnouncementReadStore();
    _announcementObserver = _AnnouncementNavigatorObserver(
      _handleNavigationChanged,
    );
    WidgetsBinding.instance.addObserver(this);
    _app.addListener(_handleAppChanged);
    unawaited(_app.initialize());
    unawaited(_restoreAppearance());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkAnnouncement());
    });
  }

  Future<void> _restoreAppearance() async {
    final value = await _preferences.appearance();
    final mode = switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    if (mounted) setState(() => _themeMode = mode);
  }

  void _setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    setState(() => _themeMode = mode);
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    unawaited(_preferences.setAppearance(value));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appIsActive == active) return;
    _appIsActive = active;
    if (active) {
      unawaited(_checkAnnouncement());
      if (_pendingAnnouncement != null) {
        unawaited(_presentPendingAnnouncement());
      }
    }
  }

  String? get _currentAnnouncementTarget {
    return switch (_app.bootState) {
      AppBootState.restoring => null,
      AppBootState.signedIn => _app.serverUrl,
      AppBootState.signedOut => AppConfig.defaultServerUrl,
    };
  }

  bool get _navigationBlocked {
    return _navigatorKey.currentState?.canPop() ?? false;
  }

  void _handleAppChanged() {
    final target = _currentAnnouncementTarget;
    if (target != _announcementTarget) {
      _announcementTarget = target;
      _lastAnnouncementCheck = null;
      _pendingAnnouncement = null;
      _pendingAnnouncementServer = null;
    }
    if (target != null) {
      unawaited(_checkAnnouncement());
    }
  }

  void _handleNavigationChanged() {
    if (_pendingAnnouncement != null && !_navigationBlocked) {
      unawaited(_presentPendingAnnouncement());
    } else if (!_navigationBlocked && _appIsActive) {
      unawaited(_checkAnnouncement());
    }
  }

  Future<void> _checkAnnouncement() async {
    if (!mounted || !_appIsActive || _checkingAnnouncement) return;
    final target = _currentAnnouncementTarget;
    if (target == null) return;
    if (target != _announcementTarget) {
      _announcementTarget = target;
      _lastAnnouncementCheck = null;
      _pendingAnnouncement = null;
      _pendingAnnouncementServer = null;
    }
    final now = DateTime.now();
    if (_lastAnnouncementCheck != null &&
        now.difference(_lastAnnouncementCheck!) < const Duration(seconds: 60)) {
      return;
    }
    _lastAnnouncementCheck = now;
    _checkingAnnouncement = true;
    final client = ApiClient(serverUrl: target);
    try {
      final announcement = await client.announcement();
      if (!mounted || target != _currentAnnouncementTarget) return;
      if (announcement == null || !announcement.isDisplayable) {
        if (_pendingAnnouncementServer == target) {
          _pendingAnnouncement = null;
          _pendingAnnouncementServer = null;
        }
        return;
      }
      final unread = await _announcementReadStore.isUnread(
        announcement,
        serverUrl: target,
      );
      if (!mounted || target != _currentAnnouncementTarget) return;
      if (!unread) {
        if (_pendingAnnouncementServer == target) {
          _pendingAnnouncement = null;
          _pendingAnnouncementServer = null;
        }
        return;
      }
      _pendingAnnouncement = announcement;
      _pendingAnnouncementServer = target;
      if (!_navigationBlocked) {
        unawaited(_presentPendingAnnouncement());
      }
    } catch (_) {
      // Announcements must never block sign-in or normal app use.
    } finally {
      client.close();
      _checkingAnnouncement = false;
    }
  }

  Future<void> _presentPendingAnnouncement() async {
    if (!mounted ||
        !_appIsActive ||
        _showingAnnouncement ||
        _navigationBlocked) {
      return;
    }
    final announcement = _pendingAnnouncement;
    final server = _pendingAnnouncementServer;
    if (announcement == null || server == null) return;
    final navigatorContext = _navigatorKey.currentContext;
    if (navigatorContext == null) return;
    _showingAnnouncement = true;
    try {
      await showAnnouncementSheet(navigatorContext, announcement);
      if (mounted &&
          _pendingAnnouncementServer == server &&
          _pendingAnnouncement?.publishedAt == announcement.publishedAt) {
        await _announcementReadStore.markRead(announcement, serverUrl: server);
        _pendingAnnouncement = null;
        _pendingAnnouncementServer = null;
      }
    } finally {
      _showingAnnouncement = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _app.removeListener(_handleAppChanged);
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Agents Anywhere',
      navigatorKey: _navigatorKey,
      navigatorObservers: <NavigatorObserver>[_announcementObserver],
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
            AppBootState.signedIn => Stack(
              children: <Widget>[
                HomeShell(
                  app: _app,
                  themeMode: _themeMode,
                  onThemeModeChanged: _setThemeMode,
                ),
                if (_app.restoreConnectionError != null)
                  Positioned(
                    left: 22,
                    right: 22,
                    top: 70,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 540),
                        child: _RestoreConnectionBanner(
                          message: _app.restoreConnectionError!,
                          onRetry: () => unawaited(_app.refreshDashboard()),
                          onReturnToLogin: () => unawaited(_app.logout()),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          };
        },
      ),
    );
  }
}

class _RestoreConnectionBanner extends StatelessWidget {
  const _RestoreConnectionBanner({
    required this.message,
    required this.onRetry,
    required this.onReturnToLogin,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onReturnToLogin;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.elevatedFill,
      elevation: 8,
      shadowColor: palette.controlShadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.stroke),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: <Widget>[
            AppSymbol('wifi.exclamationmark', size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Text(
                    '暂时无法连接，正在显示本地内容',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<int>(
              tooltip: '连接选项',
              icon: const AppSymbol('ellipsis', size: 18),
              color: palette.elevatedFill,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: palette.stroke),
              ),
              onSelected: (value) {
                if (value == 0) {
                  onRetry();
                } else {
                  onReturnToLogin();
                }
              },
              itemBuilder: (_) => const <PopupMenuEntry<int>>[
                PopupMenuItem<int>(value: 0, child: Text('立即重试')),
                PopupMenuItem<int>(value: 1, child: Text('返回登录')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AnnouncementNavigatorObserver extends NavigatorObserver {
  _AnnouncementNavigatorObserver(this.onChanged);

  final VoidCallback onChanged;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    onChanged();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    onChanged();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    onChanged();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    onChanged();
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
