import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';
import '../chat/chat_screen.dart';

enum _SessionFilter { all, busy }

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key, required this.app});

  final AppController app;

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  _SessionFilter _filter = _SessionFilter.all;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.app,
      builder: (context, _) {
        final dashboard = widget.app.dashboard;
        final active =
            dashboard.sessions
                .where((session) => !session.archived)
                .where(
                  (session) =>
                      _filter == _SessionFilter.all || session.status.isBusy,
                )
                .toList()
              ..sort(_sortSessions);
        final groups = _groupSessions(active, dashboard.projects);
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: widget.app.refreshDashboard,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverToBoxAdapter(child: _buildHeader(context, active.length)),
                if (widget.app.error != null)
                  SliverToBoxAdapter(
                    child: InlineError(
                      message: widget.app.error!,
                      onRetry: widget.app.refreshDashboard,
                    ),
                  ),
                if (widget.app.refreshing && dashboard.sessions.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: LoadingPane(label: '正在同步工作台'),
                  )
                else if (groups.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: LucideIcons.messagesSquare,
                      title: _filter == _SessionFilter.busy
                          ? '没有正在运行的会话'
                          : '还没有会话',
                      description: _filter == _SessionFilter.busy
                          ? '智能体开始执行任务后，会在这里显示实时状态。'
                          : '连接工作设备后，可以新建会话或等待 Codex 会话同步。',
                      action: FilledButton.icon(
                        onPressed: () => _startNewSession(context),
                        icon: const Icon(LucideIcons.plus, size: 17),
                        label: const Text('新建会话'),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                    sliver: SliverList.builder(
                      itemCount: groups.length,
                      itemBuilder: (context, index) {
                        final group = groups[index];
                        return _SessionGroup(
                          project: group.project,
                          sessions: group.sessions,
                          onOpen: (session) => _openSession(context, session),
                        );
                      },
                    ),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 20 + MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, int count) {
    final palette = context.palette;
    final dashboard = widget.app.dashboard;
    final onlineDevices = dashboard.connectors
        .where((device) => device.online)
        .length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Agents Anywhere',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$onlineDevices 台设备在线 · $count 个进行中会话',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              GlassIconButton(
                icon: LucideIcons.squarePen,
                tooltip: '新建会话',
                emphasized: true,
                onPressed: () => _startNewSession(context),
              ),
              const SizedBox(width: 5),
              GlassIconButton(
                icon: LucideIcons.refreshCw,
                tooltip: '刷新',
                onPressed: widget.app.refreshing
                    ? null
                    : widget.app.refreshDashboard,
              ),
            ],
          ),
          const SizedBox(height: 18),
          _FilterControl(
            value: _filter,
            onChanged: (value) => setState(() => _filter = value),
          ),
        ],
      ),
    );
  }

  List<_SessionGroupData> _groupSessions(
    List<SessionSummary> sessions,
    List<DashboardProject> projects,
  ) {
    final byProject = <String?, List<SessionSummary>>{};
    for (final session in sessions) {
      byProject
          .putIfAbsent(session.projectId, () => <SessionSummary>[])
          .add(session);
    }
    final projectById = <String, DashboardProject>{
      for (final project in projects) project.id: project,
    };
    final groups = <_SessionGroupData>[];
    for (final project in projects) {
      final items = byProject[project.id];
      if (items != null && items.isNotEmpty) {
        groups.add(_SessionGroupData(project: project, sessions: items));
      }
    }
    final ungrouped = <SessionSummary>[
      ...?byProject[null],
      for (final entry in byProject.entries)
        if (entry.key != null && !projectById.containsKey(entry.key))
          ...entry.value,
    ];
    if (ungrouped.isNotEmpty) {
      ungrouped.sort(_sortSessions);
      groups.add(_SessionGroupData(project: null, sessions: ungrouped));
    }
    groups.sort((left, right) {
      if (left.project?.pinned == true && right.project?.pinned != true) {
        return -1;
      }
      if (right.project?.pinned == true && left.project?.pinned != true) {
        return 1;
      }
      final leftDate =
          left.sessions.first.sortAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final rightDate =
          right.sessions.first.sortAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return rightDate.compareTo(leftDate);
    });
    return groups;
  }

  int _sortSessions(SessionSummary left, SessionSummary right) {
    if (left.status.isBusy != right.status.isBusy) {
      return left.status.isBusy ? -1 : 1;
    }
    if (left.pinned != right.pinned) return left.pinned ? -1 : 1;
    final leftDate = left.sortAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final rightDate = right.sortAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final byDate = rightDate.compareTo(leftDate);
    return byDate == 0 ? left.id.compareTo(right.id) : byDate;
  }

  void _openSession(BuildContext context, SessionSummary session) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => ChatScreen(
          app: widget.app,
          session: session,
          onMenu: () {},
          onOpenDevice: (_) {},
        ),
      ),
    );
  }

  Future<void> _startNewSession(BuildContext context) async {
    HapticFeedback.selectionClick();
    final session = await showModalBottomSheet<SessionSummary>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _NewSessionSheet(app: widget.app),
    );
    if (session != null && context.mounted) {
      _openSession(context, session);
    }
  }
}

class _FilterControl extends StatelessWidget {
  const _FilterControl({required this.value, required this.onChanged});

  final _SessionFilter value;
  final ValueChanged<_SessionFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _FilterSegment(
              label: '全部',
              selected: value == _SessionFilter.all,
              onTap: () => onChanged(_SessionFilter.all),
            ),
          ),
          Expanded(
            child: _FilterSegment(
              label: '运行中',
              selected: value == _SessionFilter.busy,
              onTap: () => onChanged(_SessionFilter.busy),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterSegment extends StatelessWidget {
  const _FilterSegment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: selected ? palette.background : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: selected ? palette.foreground : palette.secondaryText,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionGroupData {
  const _SessionGroupData({required this.project, required this.sessions});

  final DashboardProject? project;
  final List<SessionSummary> sessions;
}

class _SessionGroup extends StatelessWidget {
  const _SessionGroup({
    required this.project,
    required this.sessions,
    required this.onOpen,
  });

  final DashboardProject? project;
  final List<SessionSummary> sessions;
  final ValueChanged<SessionSummary> onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionLabel(
          project?.name ?? '未分组',
          trailing: Text(
            '${sessions.length}',
            style: TextStyle(color: palette.tertiaryText, fontSize: 11),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: palette.groupedFill,
            borderRadius: BorderRadius.circular(14),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: <Widget>[
              for (var index = 0; index < sessions.length; index++) ...<Widget>[
                _SessionRow(
                  session: sessions[index],
                  onTap: () => onOpen(sessions[index]),
                ),
                if (index != sessions.length - 1)
                  Divider(height: 0.7, indent: 49, color: palette.stroke),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session, required this.onTap});

  final SessionSummary session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 25,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SessionStatusIcon(session: session),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          session.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: session.unread
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      if (session.pinned)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(
                            LucideIcons.pin,
                            size: 12,
                            color: palette.tertiaryText,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          '${session.runtimeName ?? session.runtimeKind ?? 'Agent'} · ${session.statusLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      if (session.lastActivityAt != null) ...<Widget>[
                        Text(
                          '  ·  ',
                          style: TextStyle(
                            color: palette.tertiaryText,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          _relativeTime(session.lastActivityAt!),
                          style: TextStyle(
                            color: palette.tertiaryText,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              LucideIcons.chevronRight,
              size: 15,
              color: palette.tertiaryText,
            ),
          ],
        ),
      ),
    );
  }

  String _relativeTime(DateTime date) {
    final delta = DateTime.now().difference(date);
    if (delta.inMinutes < 1) return '刚刚';
    if (delta.inHours < 1) return '${delta.inMinutes} 分钟前';
    if (delta.inDays < 1) return '${delta.inHours} 小时前';
    if (delta.inDays < 7) return '${delta.inDays} 天前';
    return '${date.month}/${date.day}';
  }
}

class _NewSessionSheet extends StatefulWidget {
  const _NewSessionSheet({required this.app});

  final AppController app;

  @override
  State<_NewSessionSheet> createState() => _NewSessionSheetState();
}

class _NewSessionSheetState extends State<_NewSessionSheet> {
  final TextEditingController _messageController = TextEditingController();
  DashboardProject? _project;
  DashboardRuntime? _runtime;
  bool _submitting = false;
  String? _error;

  List<DashboardRuntime> get _availableRuntimes {
    final project = _project;
    if (project == null) return const <DashboardRuntime>[];
    return widget.app.dashboard.runtimes
        .where(
          (runtime) =>
              runtime.connectorId == project.connectorId && runtime.usable,
        )
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    final projects = widget.app.dashboard.projects;
    if (projects.isNotEmpty) {
      _project = projects.first;
      _selectFirstRuntime();
    }
  }

  void _selectFirstRuntime() {
    final runtimes = _availableRuntimes;
    _runtime = runtimes.isEmpty ? null : runtimes.first;
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      '新建会话',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(LucideIcons.x, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _SelectorRow(
                label: '项目',
                value: _project?.name ?? '没有可用项目',
                icon: LucideIcons.folder,
                enabled:
                    widget.app.dashboard.projects.isNotEmpty && !_submitting,
                onTap: _chooseProject,
              ),
              const SizedBox(height: 9),
              _SelectorRow(
                label: '智能体',
                value: _runtime?.displayName ?? '此设备没有可用 Agent',
                icon: LucideIcons.bot,
                enabled: _availableRuntimes.isNotEmpty && !_submitting,
                onTap: _chooseRuntime,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _messageController,
                enabled: !_submitting,
                minLines: 3,
                maxLines: 7,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 15.5, height: 1.45),
                decoration: const InputDecoration(
                  hintText: '描述你想让智能体完成的任务',
                  alignLabelWithHint: true,
                ),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 11),
                Text(
                  _error!,
                  style: TextStyle(color: palette.danger, fontSize: 12.5),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _canSubmit ? _submit : null,
                child: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('开始任务'),
              ),
              const SizedBox(height: 8),
              Text(
                '会话会绑定当前项目和设备中的 Agent 配置。',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.tertiaryText, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _canSubmit =>
      !_submitting &&
      _project != null &&
      _runtime != null &&
      _messageController.text.trim().isNotEmpty;

  Future<void> _chooseProject() async {
    final project = await showModalBottomSheet<DashboardProject>(
      context: context,
      builder: (sheetContext) {
        final projects = widget.app.dashboard.projects;
        return SafeArea(
          top: false,
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 18),
            itemCount: projects.length,
            itemBuilder: (context, index) {
              final item = projects[index];
              return ListTile(
                leading: const Icon(LucideIcons.folder, size: 19),
                title: Text(item.name),
                subtitle: Text(
                  item.workspacePath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: item.id == _project?.id
                    ? const Icon(LucideIcons.check, size: 18)
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(item),
              );
            },
          ),
        );
      },
    );
    if (project == null) return;
    setState(() {
      _project = project;
      _selectFirstRuntime();
    });
  }

  Future<void> _chooseRuntime() async {
    final runtimes = _availableRuntimes;
    final runtime = await showModalBottomSheet<DashboardRuntime>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 18),
            itemCount: runtimes.length,
            itemBuilder: (context, index) {
              final item = runtimes[index];
              return ListTile(
                leading: const Icon(LucideIcons.bot, size: 19),
                title: Text(item.displayName),
                subtitle: Text(
                  '${item.typeDisplayName} · ${item.transportStatus}',
                ),
                trailing: item.runtimeId == _runtime?.runtimeId
                    ? const Icon(LucideIcons.check, size: 18)
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(item),
              );
            },
          ),
        );
      },
    );
    if (runtime != null) setState(() => _runtime = runtime);
  }

  Future<void> _submit() async {
    final project = _project;
    final runtime = _runtime;
    final message = _messageController.text.trim();
    if (project == null || runtime == null || message.isEmpty || _submitting) {
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final session = await widget.app.createSession(
        project: project,
        runtime: runtime,
        content: message,
      );
      if (mounted) Navigator.of(context).pop(session);
    } on AppException catch (error) {
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } catch (error) {
      setState(() {
        _submitting = false;
        _error = '创建失败：$error';
      });
    }
  }
}

class _SelectorRow extends StatelessWidget {
  const _SelectorRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.groupedFill,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 18, color: palette.secondaryText),
              const SizedBox(width: 10),
              SizedBox(
                width: 44,
                child: Text(
                  label,
                  style: TextStyle(color: palette.secondaryText, fontSize: 12),
                ),
              ),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                LucideIcons.chevronDown,
                size: 15,
                color: enabled ? palette.secondaryText : palette.tertiaryText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
