import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/storage/credential_store.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/native_sidebar_drawer.dart';
import '../chat/chat_screen.dart';
import '../chat/new_session_screen.dart';
import '../devices/devices_screen.dart';
import '../settings/settings_screen.dart';
import 'chat_selection.dart';
import 'chat_sidebar.dart';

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

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  late final AppPreferences _preferences;
  ChatSelection _selection = ChatSelection.newSession();
  String? _newSessionProjectId;
  String? _newSessionConnectorId;
  String? _newSessionWorkspace;
  bool _sidebarOpen = false;
  bool _projectMode = true;
  bool _compactSessions = false;
  bool _revealAnimations = true;
  bool _preferencesLoaded = false;
  bool? _lastSplit;

  bool get _isSplit => _lastSplit ?? false;

  @override
  void initState() {
    super.initState();
    _preferences = AppPreferences();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadPreferences());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final split = MediaQuery.sizeOf(context).shortestSide >= 600;
    if (_lastSplit == split) return;
    _lastSplit = split;
    _sidebarOpen = split;
  }

  Future<void> _loadPreferences() async {
    final values = await Future.wait<Object>(<Future<Object>>[
      _preferences.projectMode(),
      _preferences.compactSessions(),
      _preferences.revealAnimations(),
    ]);
    if (!mounted) return;
    setState(() {
      _projectMode = values[0] as bool;
      _compactSessions = values[1] as bool;
      _revealAnimations = values[2] as bool;
      _preferencesLoaded = true;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.app.refreshDashboard());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _select(ChatSelection selection) {
    setState(() {
      _selection = selection;
      if (!_isSplit) _sidebarOpen = false;
    });
  }

  void _openNewSession() {
    setState(() {
      _newSessionProjectId = null;
      _newSessionConnectorId = null;
      _newSessionWorkspace = null;
      _selection = ChatSelection.newSession();
      if (!_isSplit) _sidebarOpen = false;
    });
  }

  void _openProjectSession(String projectId) {
    setState(() {
      _newSessionProjectId = projectId;
      _newSessionConnectorId = null;
      _newSessionWorkspace = null;
      _selection = ChatSelection.newSession();
      if (!_isSplit) _sidebarOpen = false;
    });
  }

  void _openDeviceSession(String connectorId, {String? workspace}) {
    setState(() {
      _newSessionProjectId = null;
      _newSessionConnectorId = connectorId;
      _newSessionWorkspace = workspace;
      _selection = ChatSelection.newSession();
      if (!_isSplit) _sidebarOpen = false;
    });
  }

  Future<void> _setProjectMode(bool value) async {
    if (_projectMode == value) return;
    setState(() => _projectMode = value);
    await _preferences.setProjectMode(value);
  }

  Future<void> _setCompactSessions(bool value) async {
    if (_compactSessions == value) return;
    setState(() => _compactSessions = value);
    await _preferences.setCompactSessions(value);
  }

  Future<void> _setRevealAnimations(bool value) async {
    if (_revealAnimations == value) return;
    setState(() => _revealAnimations = value);
    await _preferences.setRevealAnimations(value);
  }

  Future<void> _openSettings() async {
    await showSettingsSheet(
      context,
      app: widget.app,
      themeMode: widget.themeMode,
      onThemeModeChanged: widget.onThemeModeChanged,
      projectMode: _projectMode,
      compactSessions: _compactSessions,
      onProjectModeChanged: _setProjectMode,
      onCompactSessionsChanged: _setCompactSessions,
      revealAnimations: _revealAnimations,
      onRevealAnimationsChanged: _setRevealAnimations,
    );
    if (mounted && !_isSplit) setState(() => _sidebarOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final split = MediaQuery.sizeOf(context).shortestSide >= 600;
    return AnimatedBuilder(
      animation: widget.app,
      builder: (context, _) {
        if (!_preferencesLoaded) {
          // Avoid briefly rendering the retired three-tab shell while the two
          // persisted sidebar preferences are read.
          return ColoredBox(color: context.palette.background);
        }
        final sidebar = ChatSidebar(
          app: widget.app,
          selection: _selection,
          showsSessionList: !_projectMode,
          compactSessionList: _compactSessions,
          onNewSession: _openNewSession,
          onOpenDevice: (id) => _select(ChatSelection.device(id)),
          onOpenSession: (id) => _select(ChatSelection.session(id)),
          onNewProjectSession: _openProjectSession,
          onOpenSettings: _openSettings,
          onShowsSessionListChanged: (value) {
            unawaited(_setProjectMode(!value));
          },
        );

        final Widget content;
        switch (_selection.kind) {
          case ChatSelectionKind.device:
            final connector = widget.app.dashboard.connectorById(
              _selection.id ?? '',
            );
            content = connector == null
                ? _MissingDestination(onMenu: _toggleSidebar)
                : DevicesScreen(
                    key: ValueKey<String>('device-${connector.id}'),
                    app: widget.app,
                    connector: connector,
                    projectMode: _projectMode,
                    onMenu: _toggleSidebar,
                    onOpenSession: (id) => _select(ChatSelection.session(id)),
                    onNewSession: (path) =>
                        _openDeviceSession(connector.id, workspace: path),
                    onNewProjectSession: _openProjectSession,
                    onDeleted: _openNewSession,
                  );
          case ChatSelectionKind.session:
            final session = widget.app.dashboard.sessions
                .where((item) => item.id == _selection.id)
                .firstOrNull;
            content = session == null
                ? _MissingDestination(onMenu: _toggleSidebar)
                : ChatScreen(
                    key: ValueKey<String>('session-${session.id}'),
                    app: widget.app,
                    session: session,
                    onMenu: _toggleSidebar,
                    onOpenDevice: (id) => _select(ChatSelection.device(id)),
                  );
          case ChatSelectionKind.newSession:
            content = NewSessionScreen(
              key: ValueKey<String>(
                'new-session-${_newSessionProjectId ?? ''}::'
                '${_newSessionConnectorId ?? ''}::'
                '${_newSessionWorkspace ?? ''}',
              ),
              app: widget.app,
              projectMode: _projectMode,
              initialProjectId: _newSessionProjectId,
              initialConnectorId: _newSessionConnectorId,
              initialWorkspace: _newSessionWorkspace,
              onMenu: _toggleSidebar,
              onOpenDevice: (id) => _select(ChatSelection.device(id)),
              onCreated: (session) =>
                  _select(ChatSelection.session(session.id)),
            );
        }

        return PopScope(
          canPop: !_sidebarOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _sidebarOpen) {
              setState(() => _sidebarOpen = false);
            }
          },
          child: NativeSidebarScaffold(
            isOpen: _sidebarOpen,
            isSplit: split,
            onOpenChanged: (value) {
              if (_sidebarOpen != value) setState(() => _sidebarOpen = value);
            },
            sidebar: sidebar,
            child: ColoredBox(
              color: context.palette.background,
              child: content,
            ),
          ),
        );
      },
    );
  }

  void _toggleSidebar() {
    setState(() => _sidebarOpen = !_sidebarOpen);
  }
}

class _MissingDestination extends StatelessWidget {
  const _MissingDestination({required this.onMenu});

  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SafeArea(
      bottom: false,
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 44,
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: '打开侧栏',
                    onPressed: onMenu,
                    icon: const Icon(Icons.menu, size: 22),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                '这个目标已不存在，请从侧栏重新选择。',
                style: TextStyle(color: palette.secondaryText, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
