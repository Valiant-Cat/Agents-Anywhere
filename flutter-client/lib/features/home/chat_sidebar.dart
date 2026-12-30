import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/app_symbol.dart';
import 'chat_selection.dart';
import 'pair_device_sheet.dart';
import 'project_editor_sheet.dart';

class ChatSidebar extends StatefulWidget {
  const ChatSidebar({
    super.key,
    required this.app,
    required this.selection,
    required this.showsSessionList,
    required this.compactSessionList,
    required this.onNewSession,
    required this.onOpenDevice,
    required this.onOpenSession,
    required this.onNewProjectSession,
    required this.onOpenSettings,
    required this.onShowsSessionListChanged,
  });

  final AppController app;
  final ChatSelection selection;
  final bool showsSessionList;
  final bool compactSessionList;
  final VoidCallback onNewSession;
  final ValueChanged<String> onOpenDevice;
  final ValueChanged<String> onOpenSession;
  final ValueChanged<String> onNewProjectSession;
  final VoidCallback onOpenSettings;
  final ValueChanged<bool> onShowsSessionListChanged;

  @override
  State<ChatSidebar> createState() => _ChatSidebarState();
}

class _ChatSidebarState extends State<ChatSidebar> {
  static const int _projectSessionPreview = 8;

  final Set<String> _expandedProjects = <String>{};
  final Set<String> _expandedSessionLists = <String>{};
  final Set<String> _busyProjects = <String>{};
  bool _projectsExpanded = true;

  @override
  Widget build(BuildContext context) {
    final dashboard = widget.app.dashboard;
    final activeSessions =
        dashboard.sessions
            .where((session) => !session.archived)
            .toList(growable: false)
          ..sort(_compareSessions);
    final pinned = activeSessions
        .where((session) => session.pinned)
        .toList(growable: false);
    final recent = activeSessions
        .where((session) => !session.pinned)
        .toList(growable: false);
    final loading = widget.app.refreshing && !widget.app.hasLoadedDashboard;
    final padding = MediaQuery.paddingOf(context);

    return Stack(
      children: <Widget>[
        RefreshIndicator(
          onRefresh: widget.app.refreshDashboard,
          child: ListView(
            padding: EdgeInsets.fromLTRB(0, 10, 0, padding.bottom + 94),
            children: <Widget>[
              _buildDevices(context, dashboard.connectors, loading),
              _buildPairButton(context),
              if (pinned.isNotEmpty)
                _buildSessionSection(
                  context,
                  title: '置顶',
                  sessions: pinned,
                  emptyMessage: '暂无置顶会话',
                  showContext:
                      widget.showsSessionList && !widget.compactSessionList,
                  previousForContext: _contextLookup(recent),
                ),
              if (widget.showsSessionList)
                _buildRecentHeader(context)
              else
                _buildProjects(context, dashboard, activeSessions, loading),
              if (widget.showsSessionList)
                _buildSessionSection(
                  context,
                  sessions: recent,
                  loading: loading && recent.isEmpty,
                  emptyMessage: '还没有会话',
                  showContext: !widget.compactSessionList,
                ),
            ],
          ),
        ),
        Positioned(
          left: 18,
          right: 18,
          bottom: padding.bottom < 12 ? 12 : padding.bottom,
          child: _buildBottomControls(context),
        ),
      ],
    );
  }

  Map<String, String?> _contextLookup(List<SessionSummary> recent) {
    return <String, String?>{
      for (var index = 0; index < recent.length; index++)
        recent[index].id: _sessionContext(
          recent[index],
          index == 0 ? null : recent[index - 1],
        ),
    };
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

  Widget _buildDevices(
    BuildContext context,
    List<DashboardConnector> devices,
    bool loading,
  ) {
    final palette = context.palette;
    final selectedId = widget.selection.kind == ChatSelectionKind.device
        ? widget.selection.id
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SectionTitle('设备'),
        if (loading)
          const _SidebarLoadingRow(title: '正在加载设备…')
        else if (devices.isEmpty)
          const _SidebarEmptyRow(title: '暂无设备')
        else
          for (final device in devices)
            _HoverFill(
              selected: selectedId == device.id,
              radius: 9,
              onTap: () => widget.onOpenDevice(device.id),
              onLongPress: () => _copy(device.id, '设备 ID 已复制'),
              child: SizedBox(
                height: 42,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: <Widget>[
                      StatusDot(
                        size: 7,
                        color: device.online
                            ? palette.positive
                            : palette.tertiaryText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          device.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Menlo',
                            fontSize: 13.5,
                            color: device.online
                                ? palette.foreground
                                : palette.secondaryText,
                          ),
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

  Widget _buildPairButton(BuildContext context) {
    return _HoverFill(
      onTap: () async {
        await showPairDeviceSheet(context, widget.app);
        if (mounted) unawaited(widget.app.refreshDashboard());
      },
      child: const SizedBox(
        height: 46,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: <Widget>[
              Icon(LucideIcons.plus, size: 19),
              SizedBox(width: 10),
              Text(
                '配对设备',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentHeader(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 14, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '最近',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          _SidebarMenuButton(tooltip: '列表选项', onPressed: _showListMenu),
        ],
      ),
    );
  }

  Widget _buildProjects(
    BuildContext context,
    DashboardData dashboard,
    List<SessionSummary> activeSessions,
    bool loading,
  ) {
    final palette = context.palette;
    final projects = dashboard.projects.toList(growable: false)
      ..sort((left, right) {
        if (left.pinned != right.pinned) return left.pinned ? -1 : 1;
        final leftDate =
            left.lastActivityAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final rightDate =
            right.lastActivityAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final byDate = rightDate.compareTo(leftDate);
        return byDate == 0 ? left.name.compareTo(right.name) : byDate;
      });
    final projectIds = <String>{for (final project in projects) project.id};
    final unassigned = activeSessions
        .where(
          (session) =>
              session.projectId == null ||
              !projectIds.contains(session.projectId),
        )
        .toList(growable: false);
    final pinned = projects
        .where((project) => project.pinned)
        .toList(growable: false);
    final regular = projects
        .where((project) => !project.pinned)
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (pinned.isNotEmpty) ...<Widget>[
          const _SectionTitle('置顶项目'),
          for (final project in pinned) _buildProject(project, activeSessions),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 14, 4),
          child: Row(
            children: <Widget>[
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () =>
                    setState(() => _projectsExpanded = !_projectsExpanded),
                child: SizedBox(
                  height: 44,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '项目',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: _projectsExpanded ? 0.25 : 0,
                        duration: const Duration(milliseconds: 160),
                        child: Icon(
                          LucideIcons.chevronRight,
                          size: 12,
                          color: palette.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              _SidebarMenuButton(tooltip: '列表选项', onPressed: _showListMenu),
              _SidebarMenuButton(
                tooltip: '创建项目',
                icon: LucideIcons.plus,
                onPressed: _createProject,
              ),
            ],
          ),
        ),
        if (_projectsExpanded) ...<Widget>[
          for (final project in regular) _buildProject(project, activeSessions),
          if (loading && projects.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 1.8),
                ),
              ),
            ),
          if (!loading && projects.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
              child: Text(
                '创建一个项目，开始新的任务。',
                style: TextStyle(color: palette.secondaryText, fontSize: 13),
              ),
            ),
        ],
        if (unassigned.isNotEmpty) ...<Widget>[
          const _SectionTitle('未分组会话'),
          for (var index = 0; index < unassigned.length; index++)
            _buildSessionRow(
              context,
              unassigned[index],
              previous: index == 0 ? null : unassigned[index - 1],
              showContext: false,
            ),
        ],
      ],
    );
  }

  Widget _buildProject(
    DashboardProject project,
    List<SessionSummary> activeSessions,
  ) {
    final palette = context.palette;
    final expanded = _expandedProjects.contains(project.id);
    final busy = _busyProjects.contains(project.id);
    final sessions =
        activeSessions
            .where((session) => session.projectId == project.id)
            .toList(growable: false)
          ..sort(_compareSessions);
    final showAll = _expandedSessionLists.contains(project.id);
    final visible = showAll || sessions.length <= _projectSessionPreview
        ? sessions
        : sessions
              .where(
                (session) =>
                    sessions.indexOf(session) < _projectSessionPreview ||
                    session.id == widget.selection.id,
              )
              .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _HoverFill(
          onTap: () {
            setState(() {
              if (expanded) {
                _expandedProjects.remove(project.id);
              } else {
                _expandedProjects.add(project.id);
              }
            });
          },
          onLongPress: () => _showProjectActions(project),
          child: SizedBox(
            height: 46,
            child: Row(
              children: <Widget>[
                const SizedBox(width: 14),
                AppSymbol(expanded ? 'folder.fill' : 'folder', size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    project.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    ),
                  ),
                SizedBox(
                  width: 46,
                  height: 46,
                  child: Tooltip(
                    message: '在 ${project.name} 中新建会话',
                    child: InkWell(
                      onTap: () => widget.onNewProjectSession(project.id),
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
        if (expanded) ...<Widget>[
          for (final session in visible)
            _buildSessionRow(context, session, showContext: false, inset: true),
          if (sessions.length > _projectSessionPreview)
            InkWell(
              onTap: () {
                setState(() {
                  if (showAll) {
                    _expandedSessionLists.remove(project.id);
                  } else {
                    _expandedSessionLists.add(project.id);
                  }
                });
              },
              child: SizedBox(
                height: 38,
                child: Padding(
                  padding: const EdgeInsets.only(left: 52),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      showAll
                          ? '收起'
                          : '显示更多（${sessions.length - visible.length}）',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildSessionSection(
    BuildContext context, {
    String? title,
    required List<SessionSummary> sessions,
    required String emptyMessage,
    required bool showContext,
    bool loading = false,
    Map<String, String?>? previousForContext,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title != null) _SectionTitle(title),
        if (loading)
          const _SidebarLoadingRow(title: '正在加载会话…')
        else if (sessions.isEmpty)
          _SidebarEmptyRow(title: emptyMessage)
        else
          for (var index = 0; index < sessions.length; index++)
            _buildSessionRow(
              context,
              sessions[index],
              previous: index == 0 ? null : sessions[index - 1],
              showContext: showContext,
              forceContext: previousForContext?[sessions[index].id],
            ),
      ],
    );
  }

  Widget _buildSessionRow(
    BuildContext context,
    SessionSummary session, {
    SessionSummary? previous,
    bool showContext = false,
    bool inset = false,
    String? forceContext,
  }) {
    final contextText = showContext
        ? forceContext ?? _sessionContext(session, previous)
        : null;
    return _SessionRow(
      app: widget.app,
      session: session,
      selected:
          widget.selection.kind == ChatSelectionKind.session &&
          widget.selection.id == session.id,
      inset: inset,
      context: contextText,
      onOpen: () => widget.onOpenSession(session.id),
      onLongPress: () => _showSessionActions(session),
    );
  }

  String? _sessionContext(SessionSummary? session, SessionSummary? previous) {
    if (session == null) return null;
    final dashboard = widget.app.dashboard;
    final project = dashboard.projectById(session.projectId)?.name;
    final cwdName = _pathBasename(session.cwd);
    final projectLabel = (project?.isNotEmpty == true ? project : cwdName);
    final device = previous?.connectorId == session.connectorId
        ? '^'
        : dashboard.connectorById(session.connectorId)?.name ??
              session.connectorId;
    final parts = <String?>[projectLabel, device]
        .whereType<String>()
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? null : parts.join(' · ');
  }

  String? _pathBasename(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final parts = trimmed
        .split(RegExp(r'[/\\]'))
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? null : parts.last;
  }

  Widget _buildBottomControls(BuildContext context) {
    final profile = widget.app.profile;
    return Row(
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 190),
          child: AppGlassButton(
            title: '新建会话',
            symbol: 'square.and.pencil',
            style: AppGlassButtonStyle.prominent,
            maxWidth: 190,
            onPressed: widget.onNewSession,
          ),
        ),
        const Spacer(),
        Tooltip(
          message: '账号',
          child: Material(
            color: context.palette.composerFill,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: widget.onOpenSettings,
              child: SizedBox.square(
                dimension: 48,
                child: Center(
                  child: AccountAvatarView(
                    displayName: profile?.label ?? 'Agents Anywhere',
                    imageUrl: profile?.avatar,
                    size: 38,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showListMenu() async {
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
                icon: LucideIcons.folder,
                label: '按项目',
                selected: !widget.showsSessionList,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onShowsSessionListChanged(false);
                },
              ),
              _MenuAction(
                icon: LucideIcons.messagesSquare,
                label: '全部会话',
                selected: widget.showsSessionList,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onShowsSessionListChanged(true);
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
              _MenuAction(
                icon: LucideIcons.archive,
                label: '归档会话',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_showArchivedSessions());
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showArchivedSessions() async {
    final palette = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return FractionallySizedBox(
          heightFactor: 0.76,
          child: Material(
            color: palette.elevatedFill,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: _ArchivedSessionsSheet(
              app: widget.app,
              onOpen: (id) {
                Navigator.of(sheetContext).pop();
                widget.onOpenSession(id);
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> _createProject() async {
    final project = await showProjectEditorSheet(context, app: widget.app);
    if (!mounted || project == null) return;
    setState(() {
      _projectsExpanded = true;
      _expandedProjects.add(project.id);
    });
  }

  Future<void> _showProjectActions(DashboardProject project) async {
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
                icon: LucideIcons.squarePen,
                label: '新建会话',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onNewProjectSession(project.id);
                },
              ),
              _MenuAction(
                icon: LucideIcons.pencil,
                label: '编辑项目',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await showProjectEditorSheet(
                    context,
                    app: widget.app,
                    project: project,
                  );
                },
              ),
              _MenuAction(
                icon: LucideIcons.pin,
                label: project.pinned ? '取消置顶' : '置顶',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await _runProjectOperation(
                    project.id,
                    () => widget.app.updateProject(
                      project.id,
                      pinned: !project.pinned,
                    ),
                  );
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
              _MenuAction(
                icon: LucideIcons.archive,
                label: '归档项目会话',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await _confirmArchiveProject(project);
                },
              ),
              _MenuAction(
                icon: LucideIcons.trash2,
                label: '删除项目',
                destructive: true,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await _confirmDeleteProject(project);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _runProjectOperation(
    String projectId,
    Future<Object?> Function() operation,
  ) async {
    if (_busyProjects.contains(projectId)) return;
    setState(() => _busyProjects.add(projectId));
    await operation();
    if (mounted) {
      setState(() => _busyProjects.remove(projectId));
      if (widget.app.error != null) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(widget.app.error!)));
      }
    }
  }

  Future<void> _confirmArchiveProject(DashboardProject project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('归档这个项目的会话？'),
        content: Text('确定要归档“${project.name}”下的所有会话吗？项目会保留，之后仍可继续创建会话。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('归档'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _runProjectOperation(
        project.id,
        () => widget.app.archiveProjectSessions(project.id, archived: true),
      );
    }
  }

  Future<void> _confirmDeleteProject(DashboardProject project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除项目？'),
        content: const Text('只有没有会话的项目可以删除，设备上的文件会保留。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _runProjectOperation(
        project.id,
        () => widget.app.deleteProject(project.id),
      );
    }
  }

  Future<void> _showSessionActions(SessionSummary session) async {
    final palette = context.palette;
    final canMutate = !session.id.startsWith('local:');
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
                icon: LucideIcons.folder,
                label: '打开',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onOpenSession(session.id);
                },
              ),
              if (session.canRename == true && canMutate)
                _MenuAction(
                  icon: LucideIcons.pencil,
                  label: '重命名',
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_renameSession(session));
                  },
                ),
              _MenuAction(
                icon: LucideIcons.pin,
                label: session.pinned ? '取消置顶' : '置顶',
                enabled: canMutate,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await widget.app.setSessionPinned(
                    session.id,
                    !session.pinned,
                  );
                },
              ),
              _MenuAction(
                icon: LucideIcons.archive,
                label: session.archived ? '恢复' : '归档',
                enabled: canMutate,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final archived = await widget.app.setSessionArchived(
                    session.id,
                    !session.archived,
                  );
                  if (archived &&
                      !session.archived &&
                      widget.selection.kind == ChatSelectionKind.session &&
                      widget.selection.id == session.id) {
                    widget.onNewSession();
                  }
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
              _MenuAction(
                icon: LucideIcons.copy,
                label: '复制会话 ID',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _copy(session.id, '会话 ID 已复制');
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _renameSession(SessionSummary session) async {
    final controller = TextEditingController(text: session.title ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('重命名会话'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(hintText: '会话名称'),
            onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(controller.text),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty) return;
    final updated = await widget.app.renameSession(session.id, title);
    if (updated == null && mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(widget.app.error ?? '重命名失败')));
    }
  }

  Future<void> _copy(String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 900),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.app,
    required this.session,
    required this.selected,
    required this.inset,
    required this.context,
    required this.onOpen,
    required this.onLongPress,
  });

  final AppController app;
  final SessionSummary session;
  final bool selected;
  final bool inset;
  final String? context;
  final VoidCallback onOpen;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext buildContext) {
    final palette = buildContext.palette;
    final indicator = _SessionIndicator(session: session);
    return Material(
      color: selected ? palette.sidebarSelection : Colors.transparent,
      child: InkWell(
        onTap: onOpen,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: EdgeInsets.fromLTRB(inset ? 33 : 24, 7, 18, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    SessionAgentIcon(
                      runtime: session.runtimeName ?? session.runtimeKind ?? '',
                      runtimeKind: session.runtimeKind,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        session.title?.trim().isNotEmpty == true
                            ? session.title!
                            : '未命名会话',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                    const SizedBox(width: 8),
                    indicator,
                  ],
                ),
                if (context != null && context!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    context!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionIndicator extends StatelessWidget {
  const _SessionIndicator({required this.session});

  final SessionSummary session;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (session.status == SessionStatus.waitingApproval) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF00C7A5).withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(99),
        ),
        child: const Text(
          '等待批准',
          style: TextStyle(
            color: Color(0xFF00B89C),
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
    }
    if (session.status.isBusy &&
        session.status != SessionStatus.waitingApproval) {
      return const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 1.5),
      );
    }
    if (session.unread) {
      return StatusDot(size: 8, color: palette.positive);
    }
    return const SizedBox.shrink();
  }
}

class _ArchivedSessionsSheet extends StatefulWidget {
  const _ArchivedSessionsSheet({required this.app, required this.onOpen});

  final AppController app;
  final ValueChanged<String> onOpen;

  @override
  State<_ArchivedSessionsSheet> createState() => _ArchivedSessionsSheetState();
}

class _ArchivedSessionsSheetState extends State<_ArchivedSessionsSheet> {
  final Set<String> _busy = <String>{};

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final sessions =
        widget.app.dashboard.sessions
            .where((session) => session.archived)
            .toList(growable: false)
          ..sort(
            (left, right) => (right.lastActivityAt ?? DateTime(0)).compareTo(
              left.lastActivityAt ?? DateTime(0),
            ),
          );
    return Column(
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Row(
            children: <Widget>[
              const SizedBox(width: 52),
              const Expanded(
                child: Text(
                  '归档会话',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(
                width: 52,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.of(context).pop(),
                  child: const Center(child: AppSymbol('xmark', size: 19)),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 0.7, color: palette.stroke),
        Expanded(
          child: sessions.isEmpty
              ? Center(
                  child: Text(
                    '暂无归档会话',
                    style: TextStyle(color: palette.secondaryText),
                  ),
                )
              : ListView.separated(
                  itemCount: sessions.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 0.7, color: palette.stroke),
                  itemBuilder: (context, index) {
                    final session = sessions[index];
                    final busy = _busy.contains(session.id);
                    return InkWell(
                      onTap: () => widget.onOpen(session.id),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 8, 12),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    session.displayTitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 15),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    widget.app.dashboard
                                            .projectById(session.projectId)
                                            ?.name ??
                                        session.cwd ??
                                        '',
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
                            SizedBox(
                              width: 44,
                              height: 44,
                              child: busy
                                  ? const Center(
                                      child: SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                        ),
                                      ),
                                    )
                                  : IconButton(
                                      tooltip: '恢复会话',
                                      onPressed: () => _restore(session.id),
                                      icon: const Icon(
                                        LucideIcons.history,
                                        size: 19,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _restore(String id) async {
    setState(() => _busy.add(id));
    await widget.app.setSessionArchived(id, false);
    if (mounted) setState(() => _busy.remove(id));
  }
}

class _HoverFill extends StatelessWidget {
  const _HoverFill({
    required this.child,
    this.selected = false,
    this.radius = 0,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final bool selected;
  final double radius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: selected ? palette.sidebarSelection : Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: radius > 0 ? Clip.antiAlias : Clip.none,
      child: InkWell(onTap: onTap, onLongPress: onLongPress, child: child),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 6),
      child: Text(
        title,
        style: TextStyle(
          color: context.palette.secondaryText,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SidebarLoadingRow extends StatelessWidget {
  const _SidebarLoadingRow({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: <Widget>[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 1.6),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(color: palette.secondaryText, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarEmptyRow extends StatelessWidget {
  const _SidebarEmptyRow({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            title,
            style: TextStyle(
              color: context.palette.secondaryText,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarMenuButton extends StatelessWidget {
  const _SidebarMenuButton({
    required this.tooltip,
    required this.onPressed,
    this.icon = LucideIcons.ellipsis,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: Icon(icon, size: 18),
          ),
        ),
      ),
    );
  }
}

class _MenuAction extends StatelessWidget {
  const _MenuAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.destructive = false,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool destructive;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = destructive ? palette.danger : palette.foreground;
    return Opacity(
      opacity: enabled ? 1 : 0.42,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: <Widget>[
                Icon(icon, size: 19, color: color),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(color: color, fontSize: 15),
                  ),
                ),
                if (selected)
                  Icon(LucideIcons.check, size: 18, color: palette.foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
