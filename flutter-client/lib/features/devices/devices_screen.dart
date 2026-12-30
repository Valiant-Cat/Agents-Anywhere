import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/workspace_path.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/app_symbol.dart';
import '../chat/workspace_files_sheet.dart';
import '../home/project_editor_sheet.dart';
import 'device_agent_section.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({
    super.key,
    required this.app,
    required this.connector,
    required this.onMenu,
    required this.onOpenSession,
    required this.onNewSession,
    required this.onNewProjectSession,
    required this.onDeleted,
    this.projectMode = true,
  });

  final AppController app;
  final DashboardConnector connector;
  final VoidCallback onMenu;
  final ValueChanged<String> onOpenSession;
  final ValueChanged<String?> onNewSession;
  final ValueChanged<String> onNewProjectSession;
  final VoidCallback onDeleted;
  final bool projectMode;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

enum _SessionFilter { active, archived, all }

class _DevicesScreenState extends State<DevicesScreen> {
  final ScrollController _scrollController = ScrollController();
  final Set<String> _selectedSessionIds = <String>{};
  _SessionFilter _filter = _SessionFilter.active;
  String? _projectId;
  bool _selecting = false;
  bool _projectsExpanded = false;
  bool _working = false;
  bool _showsTitle = false;
  Map<String, dynamic>? _deviceSettings;
  bool _loadingDeviceSettings = false;
  bool _savingDeviceSettings = false;
  int _deviceSettingsGeneration = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    unawaited(_loadDeviceSettings());
  }

  @override
  void didUpdateWidget(covariant DevicesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connector.id != widget.connector.id) {
      _deviceSettings = null;
      _deviceSettingsGeneration += 1;
      _savingDeviceSettings = false;
      _loadingDeviceSettings = false;
      unawaited(_loadDeviceSettings());
    }
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final shows = _scrollController.offset > 56;
    if (shows != _showsTitle) setState(() => _showsTitle = shows);
  }

  @override
  void dispose() {
    _deviceSettingsGeneration += 1;
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  List<SessionSummary> get _connectorSessions {
    return widget.app.dashboard.sessions
        .where((session) => session.connectorId == widget.connector.id)
        .toList(growable: false)
      ..sort(_compareSessions);
  }

  List<DashboardProject> get _projects {
    return widget.app.dashboard.projects
        .where((project) => project.connectorId == widget.connector.id)
        .toList(growable: false)
      ..sort((left, right) {
        if (left.pinned != right.pinned) return left.pinned ? -1 : 1;
        final leftDate =
            left.lastActivityAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final rightDate =
            right.lastActivityAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final byTime = rightDate.compareTo(leftDate);
        return byTime == 0 ? left.name.compareTo(right.name) : byTime;
      });
  }

  List<_WorkspaceChoice> get _workspaceChoices {
    final device =
        widget.app.dashboard.connectorById(widget.connector.id) ??
        widget.connector;
    final seen = <String>{};
    final choices = <_WorkspaceChoice>[];

    void addPath(String? raw) {
      final path = raw?.trim();
      if (path == null || path.isEmpty) return;
      final key = workspaceComparisonKey(path, deviceOS: device.deviceOs);
      if (key == null || !seen.add(key)) return;
      choices.add(_WorkspaceChoice(id: key, path: path));
    }

    for (final session in _connectorSessions) {
      addPath(session.cwd);
    }
    for (final project in _projects) {
      addPath(project.workspacePath);
    }
    return choices;
  }

  List<SessionSummary> get _filteredSessions {
    return _connectorSessions
        .where((session) {
          if (_projectId != null && session.projectId != _projectId) {
            return false;
          }
          return switch (_filter) {
            _SessionFilter.active => !session.archived,
            _SessionFilter.archived => session.archived,
            _SessionFilter.all => true,
          };
        })
        .toList(growable: false);
  }

  int _compareSessions(SessionSummary left, SessionSummary right) {
    final leftDate =
        left.sortAt ??
        left.lastActivityAt ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final rightDate =
        right.sortAt ??
        right.lastActivityAt ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final byTime = rightDate.compareTo(leftDate);
    return byTime == 0 ? left.id.compareTo(right.id) : byTime;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.app,
      builder: (context, _) {
        final connector = widget.app.dashboard.connectorById(
          widget.connector.id,
        );
        final device = connector ?? widget.connector;
        return PopScope(
          canPop: !_selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _selecting) _stopSelecting();
          },
          child: Stack(
            children: <Widget>[
              Column(
                children: <Widget>[
                  _DeviceToolbar(
                    connector: device,
                    showsTitle: _showsTitle,
                    onMenu: widget.onMenu,
                    onActions: _showDeviceActions,
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _refresh,
                      child: CustomScrollView(
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: <Widget>[
                          _sectionSliver(
                            _DeviceHeader(connector: device),
                            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 32)),
                          _sectionSliver(
                            DeviceAgentSection(
                              app: widget.app,
                              connector: device,
                            ),
                          ),
                          if (device.kind == 'desktop') ...<Widget>[
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 32),
                            ),
                            _sectionSliver(
                              _DeviceSettingsSection(
                                settings: _deviceSettings,
                                isLoading: _loadingDeviceSettings,
                                isSaving: _savingDeviceSettings,
                                canWrite: widget.app.isSignedIn,
                                onChanged: _setConfirmQuitOnShutdown,
                              ),
                            ),
                          ],
                          const SliverToBoxAdapter(child: SizedBox(height: 32)),
                          _sectionSliver(
                            widget.projectMode
                                ? _buildProjects(context)
                                : _buildWorkspaces(context),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 32)),
                          _sectionSliver(_buildSessions(context)),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: 32 + (_selecting ? 100 : 0),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (_selecting)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _SessionSelectionDock(
                    count: _selectedSessionIds.length,
                    restores: _filter == _SessionFilter.archived,
                    working: _working,
                    onCancel: _stopSelecting,
                    onSubmit: _archiveSelected,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionSliver(
    Widget child, {
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 24),
  }) {
    return SliverToBoxAdapter(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }

  Future<void> _refresh() async {
    await widget.app.refreshDashboard();
    await _loadDeviceSettings();
  }

  Widget _buildProjects(BuildContext context) {
    final projects = _projects;
    final palette = context.palette;
    final visible = _projectsExpanded ? projects : projects.take(4);
    final remaining = projects.length - visible.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _DeviceSectionHeader(
          title: 'Projects',
          trailing: _HeaderIconButton(
            tooltip: '创建项目',
            symbol: 'plus',
            onPressed: _createProject,
          ),
        ),
        const SizedBox(height: 4),
        if (projects.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              '还没有项目',
              style: TextStyle(color: palette.secondaryText, fontSize: 15),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 600 ? 2 : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 8) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final project in visible)
                    SizedBox(
                      width: width,
                      child: _DirectoryCard(
                        name: project.name,
                        path: project.workspacePath,
                        pinned: project.pinned,
                        onOpen: () {
                          setState(() {
                            _projectId = project.id;
                            _filter = _SessionFilter.active;
                          });
                        },
                        onNewSession: () =>
                            widget.onNewProjectSession(project.id),
                        onLongPress: () => _showProjectActions(project),
                      ),
                    ),
                ],
              );
            },
          ),
        if (projects.length > 4)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () =>
                  setState(() => _projectsExpanded = !_projectsExpanded),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(_projectsExpanded ? '收起' : '显示其余 $remaining 个'),
                  const SizedBox(width: 3),
                  const AppSymbol('chevron.right', size: 12),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildWorkspaces(BuildContext context) {
    final choices = _workspaceChoices;
    final palette = context.palette;
    final visible = _projectsExpanded ? choices : choices.take(4);
    final remaining = choices.length - visible.length;
    final device =
        widget.app.dashboard.connectorById(widget.connector.id) ??
        widget.connector;
    final canReadFiles = widget.app.isSignedIn && device.online;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _DeviceSectionHeader(
          title: '工作目录',
          trailing: _HeaderIconButton(
            tooltip: '选择工作目录',
            symbol: 'plus',
            onPressed: canReadFiles ? _browseWorkspaces : null,
          ),
        ),
        const SizedBox(height: 4),
        if (choices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              '还没有工作目录',
              style: TextStyle(color: palette.secondaryText, fontSize: 15),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 600 ? 2 : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 8) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final workspace in visible)
                    SizedBox(
                      width: width,
                      child: _DirectoryCard(
                        name: workspace.name,
                        path: workspace.path,
                        onOpen: canReadFiles
                            ? () => unawaited(
                                _openWorkspaceFiles(
                                  workspace.path,
                                  workspace.name,
                                ),
                              )
                            : () {},
                        onNewSession: () => widget.onNewSession(workspace.path),
                        onLongPress: () =>
                            _showWorkspaceActions(workspace, canReadFiles),
                        canOpen: canReadFiles,
                      ),
                    ),
                ],
              );
            },
          ),
        if (choices.length > 4)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () =>
                  setState(() => _projectsExpanded = !_projectsExpanded),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(_projectsExpanded ? '收起' : '显示其余 $remaining 个'),
                  const SizedBox(width: 3),
                  AppSymbol(
                    'chevron.right',
                    size: 12,
                    color: palette.secondaryText,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSessions(BuildContext context) {
    final palette = context.palette;
    final sessions = _filteredSessions;
    final selectedProject = widget.app.dashboard.projectById(_projectId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _DeviceSectionHeader(
          title: 'Sessions',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _PillButton(
                title: _selecting ? '取消' : '选择会话',
                onPressed: _working || (sessions.isEmpty && !_selecting)
                    ? null
                    : _toggleSelecting,
              ),
              if (!_selecting) ...<Widget>[
                const SizedBox(width: 8),
                _PillButton(
                  title: _filter == _SessionFilter.archived ? '恢复全部' : '归档全部',
                  loading: _working,
                  onPressed: _working || sessions.isEmpty
                      ? null
                      : _confirmArchiveAll,
                ),
                const SizedBox(width: 4),
                _HeaderIconButton(
                  tooltip: '新建会话',
                  symbol: 'square.and.pencil',
                  onPressed: () => widget.onNewSession(null),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            for (final filter in _SessionFilter.values)
              _FilterPill(
                title: switch (filter) {
                  _SessionFilter.active => '活跃',
                  _SessionFilter.archived => '已归档',
                  _SessionFilter.all => '全部',
                },
                selected: _filter == filter,
                onPressed: () {
                  setState(() {
                    _filter = filter;
                    _selectedSessionIds.clear();
                  });
                },
              ),
            const SizedBox(width: 4),
            PopupMenuButton<String?>(
              initialValue: _projectId,
              tooltip: '选择范围',
              onSelected: (value) {
                setState(() {
                  _projectId = value;
                  _selectedSessionIds.clear();
                });
              },
              itemBuilder: (context) {
                return <PopupMenuEntry<String?>>[
                  PopupMenuItem<String?>(
                    value: null,
                    child: Text(widget.projectMode ? '全部项目' : '全部工作目录'),
                  ),
                  for (final project in _projects)
                    PopupMenuItem<String?>(
                      value: project.id,
                      child: Text(
                        widget.projectMode
                            ? project.name
                            : project.workspacePath,
                      ),
                    ),
                ];
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      selectedProject == null
                          ? (widget.projectMode ? '全部项目' : '全部工作目录')
                          : widget.projectMode
                          ? selectedProject.name
                          : workspaceName(selectedProject.workspacePath),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 3),
                    AppSymbol(
                      'chevron.down',
                      size: 12,
                      color: palette.secondaryText,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_selecting)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _toggleSelectAll,
              child: const Text('最多选择 200 个会话'),
            ),
          ),
        const SizedBox(height: 4),
        if (sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              '这里还没有会话',
              style: TextStyle(color: palette.secondaryText, fontSize: 15),
            ),
          )
        else
          for (var index = 0; index < sessions.length; index++) ...<Widget>[
            if (index > 0)
              Divider(height: 0.7, indent: 26, color: palette.stroke),
            _SessionRow(
              session: sessions[index],
              scopeSubtitle: _sessionScopeSubtitle(sessions[index]),
              selecting: _selecting,
              selected: _selectedSessionIds.contains(sessions[index].id),
              onTap: () {
                if (_selecting) {
                  setState(() {
                    if (!_selectedSessionIds.add(sessions[index].id)) {
                      _selectedSessionIds.remove(sessions[index].id);
                    }
                  });
                } else {
                  widget.onOpenSession(sessions[index].id);
                }
              },
              onLongPress: () => _showSessionActions(sessions[index]),
            ),
          ],
      ],
    );
  }

  String? _sessionScopeSubtitle(SessionSummary session) {
    final project = widget.app.dashboard.projectById(session.projectId);
    if (widget.projectMode) {
      final name = project?.name.trim();
      return name == null || name.isEmpty ? null : name;
    }
    final path = (session.cwd ?? project?.workspacePath)?.trim();
    return path == null || path.isEmpty ? null : workspaceName(path);
  }

  void _toggleSelecting() {
    setState(() {
      _selecting = !_selecting;
      _selectedSessionIds.clear();
    });
  }

  void _stopSelecting() {
    if (!_selecting && _selectedSessionIds.isEmpty) return;
    setState(() {
      _selecting = false;
      _selectedSessionIds.clear();
    });
  }

  void _toggleSelectAll() {
    final ids = _filteredSessions.take(200).map((item) => item.id).toSet();
    setState(() {
      if (_selectedSessionIds.length == ids.length &&
          _selectedSessionIds.containsAll(ids)) {
        _selectedSessionIds.clear();
      } else {
        _selectedSessionIds
          ..clear()
          ..addAll(ids);
      }
    });
  }

  Future<void> _archiveSelected() async {
    if (_selectedSessionIds.isEmpty || _working) return;
    final archived = _filter != _SessionFilter.archived;
    await _runArchive(_selectedSessionIds.toList(), archived);
  }

  Future<void> _confirmArchiveAll() async {
    final sessions = _filteredSessions;
    if (sessions.isEmpty || _working) return;
    final archived = _filter != _SessionFilter.archived;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(archived ? '归档这些会话？' : '恢复这些会话？'),
        content: const Text('这会应用到当前范围内的所有会话，包括尚未加载到列表里的会话。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(archived ? '归档' : '恢复'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _runArchive(sessions.map((item) => item.id).toList(), archived);
    }
  }

  Future<void> _runArchive(List<String> ids, bool archived) async {
    setState(() => _working = true);
    final changed = await widget.app.setSessionsArchived(
      ids,
      archived: archived,
    );
    if (!mounted) return;
    setState(() {
      _working = false;
      if (changed) {
        _selecting = false;
        _selectedSessionIds.clear();
      }
    });
    if (!changed && widget.app.error != null) {
      _showSnack(widget.app.error!);
    }
  }

  Future<void> _createProject() async {
    final project = await showProjectEditorSheet(
      context,
      app: widget.app,
      initialConnectorId: widget.connector.id,
    );
    if (project == null || !mounted) return;
    setState(() {
      _projectId = project.id;
      _filter = _SessionFilter.active;
    });
  }

  Future<void> _showProjectActions(DashboardProject project) async {
    final palette = context.palette;
    final device =
        widget.app.dashboard.connectorById(widget.connector.id) ??
        widget.connector;
    final canReadFiles = widget.app.isSignedIn && device.online;
    final hasSessions = _connectorSessions.any(
      (session) => session.projectId == project.id,
    );
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _MenuAction(
                symbol: 'square.and.pencil',
                title: '新建会话',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onNewProjectSession(project.id);
                },
              ),
              _MenuAction(
                symbol: 'folder',
                title: '文件',
                enabled: canReadFiles,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(
                    _openWorkspaceFiles(project.workspacePath, project.name),
                  );
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
              _MenuAction(
                symbol: 'pencil',
                title: '重命名项目',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await showProjectEditorSheet(
                    context,
                    app: widget.app,
                    project: project,
                    initialConnectorId: project.connectorId,
                  );
                },
              ),
              _MenuAction(
                symbol: 'pin',
                title: project.pinned ? '取消置顶' : '置顶',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(
                    widget.app.updateProject(
                      project.id,
                      pinned: !project.pinned,
                    ),
                  );
                },
              ),
              _MenuAction(
                symbol: 'doc.on.doc',
                title: '复制路径',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await Clipboard.setData(
                    ClipboardData(text: project.workspacePath),
                  );
                  if (mounted) _showSnack('路径已复制');
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
              _MenuAction(
                symbol: 'archivebox',
                title: '归档项目会话',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final confirmed = await _confirm(
                    title: '归档项目会话？',
                    message: '归档「${project.name}」中的所有会话？项目仍可用于后续会话。',
                    action: '归档',
                  );
                  if (confirmed) {
                    await widget.app.archiveProjectSessions(
                      project.id,
                      archived: true,
                    );
                  }
                },
              ),
              _MenuAction(
                symbol: 'trash',
                title: '删除项目',
                destructive: true,
                enabled: !hasSessions,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final confirmed = await _confirm(
                    title: '删除项目？',
                    message: '仅能删除空项目，工作设备上的文件会被保留。',
                    action: '删除',
                    destructive: true,
                  );
                  if (confirmed) {
                    await widget.app.deleteProject(project.id);
                    if (_projectId == project.id) {
                      setState(() => _projectId = null);
                    }
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showWorkspaceActions(
    _WorkspaceChoice workspace,
    bool canReadFiles,
  ) async {
    final palette = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _MenuAction(
                symbol: 'square.and.pencil',
                title: '新建会话',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onNewSession(workspace.path);
                },
              ),
              _MenuAction(
                symbol: 'folder',
                title: '文件',
                enabled: canReadFiles,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(
                    _openWorkspaceFiles(workspace.path, workspace.name),
                  );
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
              _MenuAction(
                symbol: 'doc.on.doc',
                title: '复制路径',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await Clipboard.setData(ClipboardData(text: workspace.path));
                  if (mounted) _showSnack('路径已复制');
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openWorkspaceFiles(String path, String name) async {
    final api = widget.app.api;
    final device =
        widget.app.dashboard.connectorById(widget.connector.id) ??
        widget.connector;
    if (api == null || !device.online || !mounted) return;
    await showWorkspaceFilesSheet(
      context,
      api: api,
      connectorId: device.id,
      root: path,
      deviceName: device.name,
      canRead: widget.app.isSignedIn && device.online,
    );
  }

  Future<void> _browseWorkspaces() async {
    final api = widget.app.api;
    final device =
        widget.app.dashboard.connectorById(widget.connector.id) ??
        widget.connector;
    if (api == null || !device.online || !mounted) return;
    final selected = await showWorkspaceFilesSheet(
      context,
      api: api,
      connectorId: device.id,
      root: '~',
      deviceName: device.name,
      canRead: widget.app.isSignedIn && device.online,
      onSelectDirectory: (_) {},
    );
    if (selected != null && mounted) {
      widget.onNewSession(selected);
    }
  }

  Future<void> _showSessionActions(SessionSummary session) async {
    final palette = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _MenuAction(
                symbol: 'arrow.right',
                title: '打开会话',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onOpenSession(session.id);
                },
              ),
              _MenuAction(
                symbol: session.archived ? 'archivebox' : 'archivebox',
                title: session.archived ? '恢复到活跃会话' : '归档会话',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await widget.app.setSessionArchived(
                    session.id,
                    !session.archived,
                  );
                },
              ),
              _MenuAction(
                symbol: 'doc.on.doc',
                title: '复制会话 ID',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await Clipboard.setData(ClipboardData(text: session.id));
                  if (mounted) _showSnack('会话 ID 已复制');
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showDeviceActions() async {
    final palette = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _MenuAction(
                symbol: 'square.and.pencil',
                title: '新建会话',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onNewSession(null);
                },
              ),
              _MenuAction(
                symbol: 'doc.on.doc',
                title: '复制设备 ID',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await Clipboard.setData(
                    ClipboardData(text: widget.connector.id),
                  );
                  if (mounted) _showSnack('设备 ID 已复制');
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
              _MenuAction(
                symbol: 'pencil',
                title: '重命名设备',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_renameDevice());
                },
              ),
              _MenuAction(
                symbol: 'key',
                title: '轮换凭据',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_rotateCredential());
                },
              ),
              _MenuAction(
                symbol: 'trash',
                title: '删除设备',
                destructive: true,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_deleteDevice());
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _renameDevice() async {
    final controller = TextEditingController(text: widget.connector.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重命名设备'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: '设备名称'),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name?.trim().isEmpty != false) return;
    await widget.app.renameConnector(widget.connector.id, name!);
  }

  Future<void> _rotateCredential() async {
    final confirmed = await _confirm(
      title: '轮换 Connector 凭据？',
      message: '当前桌面 Connector 会断开连接。请在重新连接前把新凭据替换到设备上保存的令牌。',
      action: '轮换凭据',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final response = await widget.app.rotateConnectorCredential(
      widget.connector.id,
    );
    if (!mounted || response == null) return;
    final connectorJson = asJsonMap(response['connector']);
    final connector = connectorJson.isEmpty
        ? widget.connector
        : DashboardConnector.fromJson(connectorJson);
    final token =
        stringValue(response['connectorToken']) ??
        stringValue(response['token']) ??
        '';
    if (token.isEmpty) {
      _showSnack(widget.app.error ?? '服务器没有返回新凭据');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => _ConnectorCredentialSheet(
        connector: connector,
        connectorToken: token,
        serverUrl: widget.app.serverUrl,
      ),
    );
  }

  Future<void> _deleteDevice() async {
    final confirmed = await _confirm(
      title: '删除这个设备？',
      message: '这会永久移除 ${widget.connector.name} 及其关联数据，且无法撤销。',
      action: '删除设备',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final deleted = await widget.app.deleteConnector(widget.connector.id);
    if (deleted && mounted) widget.onDeleted();
  }

  Future<void> _loadDeviceSettings() async {
    final device =
        widget.app.dashboard.connectorById(widget.connector.id) ??
        widget.connector;
    final api = widget.app.api;
    if (device.kind != 'desktop' || api == null || _savingDeviceSettings) {
      return;
    }
    final generation = ++_deviceSettingsGeneration;
    if (mounted) {
      setState(() {
        _loadingDeviceSettings = true;
      });
    }
    try {
      final response = await api.connectorDeviceSettings(device.id);
      if (!mounted ||
          generation != _deviceSettingsGeneration ||
          _savingDeviceSettings) {
        return;
      }
      setState(() {
        _deviceSettings = Map<String, dynamic>.from(
          asJsonMap(response['settings']),
        );
        _loadingDeviceSettings = false;
      });
    } on AppException catch (error) {
      if (!mounted || generation != _deviceSettingsGeneration) return;
      setState(() => _loadingDeviceSettings = false);
      if (_deviceSettings == null) {
        _showSnack(error.message);
      }
    } catch (error) {
      if (!mounted || generation != _deviceSettingsGeneration) return;
      setState(() => _loadingDeviceSettings = false);
      if (_deviceSettings == null) {
        _showSnack('无法读取设备设置：$error');
      }
    }
  }

  Future<void> _setConfirmQuitOnShutdown(bool value) async {
    final api = widget.app.api;
    final previous = _deviceSettings;
    if (api == null ||
        previous == null ||
        _savingDeviceSettings ||
        boolValue(previous['confirmQuitOnShutdown']) == value) {
      return;
    }
    _deviceSettingsGeneration += 1;
    setState(() {
      _loadingDeviceSettings = false;
      _savingDeviceSettings = true;
      _deviceSettings = <String, dynamic>{
        ...previous,
        'confirmQuitOnShutdown': value,
      };
    });
    try {
      final response = await api.updateConnectorDeviceSettings(
        widget.connector.id,
        confirmQuitOnShutdown: value,
      );
      if (!mounted) return;
      setState(() {
        _deviceSettings = Map<String, dynamic>.from(
          asJsonMap(response['settings']),
        );
        _savingDeviceSettings = false;
      });
      if (response['delivered'] is bool && !boolValue(response['delivered'])) {
        _showSnack('已保存，设备上线后生效。');
      }
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _deviceSettings = previous;
        _savingDeviceSettings = false;
      });
      _showSnack(error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deviceSettings = previous;
        _savingDeviceSettings = false;
      });
      _showSnack('无法保存设备设置：$error');
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
    bool destructive = false,
  }) async {
    final value = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              action,
              style: destructive
                  ? const TextStyle(color: Color(0xFFFF3B30))
                  : null,
            ),
          ),
        ],
      ),
    );
    return value == true;
  }

  void _showSnack(String message) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }
}

class _WorkspaceChoice {
  const _WorkspaceChoice({required this.id, required this.path});

  final String id;
  final String path;

  String get name => workspaceName(path);
}

class _DeviceToolbar extends StatelessWidget {
  const _DeviceToolbar({
    required this.connector,
    required this.showsTitle,
    required this.onMenu,
    required this.onActions,
  });

  final DashboardConnector connector;
  final bool showsTitle;
  final VoidCallback onMenu;
  final VoidCallback onActions;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final padding = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: palette.background.withValues(alpha: 0.94),
      child: Padding(
        padding: EdgeInsets.only(top: padding.top),
        child: SizedBox(
          height: 44,
          child: Row(
            children: <Widget>[
              AppToolbarButton(
                symbol: 'sidebar.left',
                tooltip: '打开侧栏',
                iconSize: 22,
                onPressed: onMenu,
              ),
              Expanded(
                child: AnimatedOpacity(
                  opacity: showsTitle ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        connector.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        _connectionDescription(connector),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AppToolbarButton(
                symbol: 'ellipsis',
                tooltip: '设备操作',
                iconSize: 21,
                onPressed: onActions,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceHeader extends StatelessWidget {
  const _DeviceHeader({required this.connector});

  final DashboardConnector connector;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          connector.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 34,
            height: 1.08,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            if (connector.online)
              AppSymbol(
                'checkmark.circle.fill',
                size: 15,
                color: palette.positive,
              )
            else
              SizedBox(
                width: 15,
                height: 15,
                child: Center(
                  child: StatusDot(
                    color: palette.secondaryText.withValues(alpha: 0.4),
                    size: 9,
                  ),
                ),
              ),
            const SizedBox(width: 6),
            Text(
              _connectionDescription(connector),
              style: TextStyle(color: palette.secondaryText, fontSize: 15),
            ),
          ],
        ),
      ],
    );
  }
}

String _connectionDescription(DashboardConnector connector) {
  final status = connector.online ? 'Online' : '设备离线';
  final os = connector.deviceOs?.trim();
  return os == null || os.isEmpty ? status : '$os · $status';
}

class _DeviceSettingsSection extends StatelessWidget {
  const _DeviceSettingsSection({
    required this.settings,
    required this.isLoading,
    required this.isSaving,
    required this.canWrite,
    required this.onChanged,
  });

  final Map<String, dynamic>? settings;
  final bool isLoading;
  final bool isSaving;
  final bool canWrite;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = canWrite && !isSaving;
    final value = boolValue(settings?['confirmQuitOnShutdown']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _DeviceSectionHeader(title: 'Device settings'),
        const SizedBox(height: 4),
        if (settings == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              isLoading ? '正在读取设备设置…' : '无法读取设备设置。',
              style: TextStyle(color: palette.secondaryText, fontSize: 15),
            ),
          )
        else
          Opacity(
            opacity: enabled ? 1 : 0.5,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Text(
                            '关机或重启前先询问',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '开启后，电脑关机或重启时，Agents Anywhere 会先询问是否退出；关闭后会直接退出，不阻止关机。',
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 13,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Transform.scale(
                      scale: 0.82,
                      alignment: Alignment.topRight,
                      child: CupertinoSwitch(
                        value: value,
                        activeTrackColor: palette.positive,
                        onChanged: enabled ? onChanged : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DirectoryCard extends StatelessWidget {
  const _DirectoryCard({
    required this.name,
    required this.path,
    required this.onOpen,
    required this.onNewSession,
    required this.onLongPress,
    this.pinned = false,
    this.canOpen = true,
  });

  final String name;
  final String path;
  final bool pinned;
  final bool canOpen;
  final VoidCallback onOpen;
  final VoidCallback onNewSession;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.groupedFill,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: canOpen ? onOpen : null,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
          child: Row(
            children: <Widget>[
              AppSymbol('folder', size: 18, color: palette.secondaryText),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (pinned) ...<Widget>[
                          const SizedBox(width: 4),
                          AppSymbol(
                            'pin',
                            size: 11,
                            color: palette.secondaryText,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontFamily: 'Menlo',
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 44,
                height: 44,
                child: Tooltip(
                  message: '新建会话',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onNewSession,
                    child: const Center(
                      child: AppSymbol('square.and.pencil', size: 18),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.session,
    required this.scopeSubtitle,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final SessionSummary session;
  final String? scopeSubtitle;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 26,
                child: selecting
                    ? AppSymbol(
                        selected ? 'checkmark.circle.fill' : 'circle',
                        size: 18,
                        color: selected
                            ? palette.foreground
                            : palette.secondaryText,
                      )
                    : Center(
                        child: _StatusDotForSession(status: session.status),
                      ),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      session.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: session.unread
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      <String>[
                        session.runtimeName ?? session.runtimeKind ?? 'Agent',
                        if (scopeSubtitle != null) scopeSubtitle!,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (session.sortAt != null)
                Text(
                  _formatActivityDate(session.sortAt!),
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatActivityDate(DateTime date) {
    final local = date.toLocal();
    return '${local.month}月${local.day}日';
  }
}

class _StatusDotForSession extends StatelessWidget {
  const _StatusDotForSession({required this.status});

  final SessionStatus status;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (status == SessionStatus.running) {
      return StatusDot(color: palette.positive, size: 8);
    }
    if (status == SessionStatus.waitingApproval ||
        status == SessionStatus.blocked) {
      return StatusDot(color: palette.warning, size: 8);
    }
    if (status == SessionStatus.error) {
      return StatusDot(color: palette.danger, size: 8);
    }
    if (status == SessionStatus.waiting ||
        status == SessionStatus.pending ||
        status == SessionStatus.stopping) {
      return const SizedBox(
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 1.7),
      );
    }
    return StatusDot(
      color: palette.secondaryText.withValues(alpha: 0.4),
      size: 8,
    );
  }
}

class _DeviceSectionHeader extends StatelessWidget {
  const _DeviceSectionHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 36,
      child: Row(
        children: <Widget>[
          Text(
            title.toUpperCase(),
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
            ),
          ),
          const Spacer(),
          trailing ?? const SizedBox.shrink(),
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.tooltip,
    required this.symbol,
    required this.onPressed,
  });

  final String tooltip;
  final String symbol;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 36,
        height: 36,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: Center(child: AppSymbol(symbol, size: 18)),
          ),
        ),
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.title,
    required this.onPressed,
    this.loading = false,
  });

  final String title;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: Material(
        color: palette.sidebarSelection,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: loading ? null : onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 30),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                widthFactor: 1,
                child: loading
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 1.6),
                      )
                    : Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.title,
    required this.selected,
    required this.onPressed,
  });

  final String title;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: selected ? palette.sidebarSelection : Colors.transparent,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: 1,
              child: Text(
                title,
                style: TextStyle(
                  color: selected ? palette.foreground : palette.secondaryText,
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionSelectionDock extends StatelessWidget {
  const _SessionSelectionDock({
    required this.count,
    required this.restores,
    required this.working,
    required this.onCancel,
    required this.onSubmit,
  });

  final int count;
  final bool restores;
  final bool working;
  final VoidCallback onCancel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, bottom + 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.composerFill,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: palette.stroke, width: 0.8),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: palette.controlShadow,
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: <Widget>[
                  Text(
                    '已选择 $count 个',
                    style: const TextStyle(
                      fontSize: 15,
                      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: working ? null : onCancel,
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 4),
                  AppGlassButton(
                    title: restores ? '恢复所选' : '归档所选',
                    style: AppGlassButtonStyle.prominent,
                    isLoading: working,
                    disabled: count == 0,
                    maxWidth: null,
                    onPressed: onSubmit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuAction extends StatelessWidget {
  const _MenuAction({
    required this.symbol,
    required this.title,
    required this.onTap,
    this.destructive = false,
    this.enabled = true,
  });

  final String symbol;
  final String title;
  final VoidCallback onTap;
  final bool destructive;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = destructive ? palette.danger : palette.foreground;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: <Widget>[
                AppSymbol(symbol, size: 19, color: color),
                const SizedBox(width: 13),
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectorCredentialSheet extends StatelessWidget {
  const _ConnectorCredentialSheet({
    required this.connector,
    required this.connectorToken,
    required this.serverUrl,
  });

  final DashboardConnector connector;
  final String connectorToken;
  final String serverUrl;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final command =
        'uvx anywhere-cli start --server-url "${serverUrl.replaceAll(RegExp(r'/$'), '')}" '
        '--connector-id "${connector.id}" --connector-token "$connectorToken"';
    return Material(
      color: palette.elevatedFill,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      connector.name,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  SheetCloseButton(
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '把新凭据保存到运行 Connector 的设备。旧凭据已经失效。',
                style: TextStyle(color: palette.secondaryText, fontSize: 14),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.groupedFill,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.stroke),
                ),
                child: SelectableText(
                  command,
                  style: const TextStyle(
                    fontFamily: 'Menlo',
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AppGlassButton(
                title: '复制命令',
                symbol: 'doc.on.doc',
                style: AppGlassButtonStyle.prominent,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: command));
                  if (context.mounted) {
                    ScaffoldMessenger.maybeOf(
                      context,
                    )?.showSnackBar(const SnackBar(content: Text('命令已复制')));
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
