import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/app_symbol.dart';
import '../home/project_editor_sheet.dart';
import 'composer_options_drawer.dart';
import 'session_composer.dart';

class NewSessionScreen extends StatefulWidget {
  const NewSessionScreen({
    super.key,
    required this.app,
    required this.projectMode,
    required this.initialProjectId,
    this.initialConnectorId,
    this.initialWorkspace,
    required this.onMenu,
    required this.onOpenDevice,
    required this.onCreated,
  });

  final AppController app;
  final bool projectMode;
  final String? initialProjectId;
  final String? initialConnectorId;
  final String? initialWorkspace;
  final VoidCallback onMenu;
  final ValueChanged<String> onOpenDevice;
  final ValueChanged<SessionSummary> onCreated;

  @override
  State<NewSessionScreen> createState() => _NewSessionScreenState();
}

class _NewSessionScreenState extends State<NewSessionScreen> {
  static const List<String> _welcomeCopy = <String>[
    '使用 {agent} 构建接下来的内容。',
    '使用 {agent} 排查一个问题。',
    '使用 {agent} 推进下一步。',
    '使用 {agent} 实现一个新功能。',
    '使用 {agent} 审查最近的改动。',
  ];

  final SessionComposerController _composer = SessionComposerController();
  late final String _copyTemplate;
  String? _connectorId;
  String? _runtimeId;
  String? _projectId;
  String? _workspace;
  String? _homePath;
  bool _loadingHome = false;
  bool _creating = false;
  String? _error;
  int _homeGeneration = 0;

  @override
  void initState() {
    super.initState();
    _copyTemplate = _welcomeCopy[math.Random().nextInt(_welcomeCopy.length)];
    _restoreInitialTarget();
  }

  @override
  void dispose() {
    _homeGeneration++;
    _composer.dispose();
    super.dispose();
  }

  void _restoreInitialTarget() {
    final dashboard = widget.app.dashboard;
    final initialProject = widget.initialProjectId == null
        ? null
        : dashboard.projectById(widget.initialProjectId);
    final requestedConnector = widget.initialConnectorId == null
        ? null
        : dashboard.connectorById(widget.initialConnectorId!);
    final connectors = dashboard.connectors.toList(growable: false)
      ..sort(_compareConnectors);
    final connectorId =
        initialProject?.connectorId ??
        requestedConnector?.id ??
        connectors.firstOrNull?.id ??
        '';
    final requestedWorkspace = widget.initialWorkspace?.trim();
    final directWorkspace =
        requestedWorkspace != null && requestedWorkspace.isNotEmpty
        ? requestedWorkspace
        : null;
    _connectorId = connectorId;
    if (initialProject?.connectorId == connectorId) {
      _projectId = initialProject?.id;
      _workspace = initialProject?.workspacePath;
    } else if (directWorkspace != null) {
      _workspace = directWorkspace;
      _projectId = _matchingProject(connectorId, directWorkspace)?.id;
    }
    _runtimeId = _firstUsableRuntime(connectorId)?.runtimeId;
    if (_workspace == null || _workspace!.trim().isEmpty) {
      unawaited(_resolveHome(connectorId));
    }
  }

  int _compareConnectors(DashboardConnector left, DashboardConnector right) {
    final byOnline = (left.online ? 0 : 1).compareTo(right.online ? 0 : 1);
    if (byOnline != 0) return byOnline;
    final byName = left.name.compareTo(right.name);
    return byName == 0 ? left.id.compareTo(right.id) : byName;
  }

  DashboardConnector? _connectorById(String? id) {
    if (id == null) return null;
    return widget.app.dashboard.connectorById(id);
  }

  List<DashboardRuntime> _runtimesFor(String? connectorId) {
    if (connectorId == null) return const <DashboardRuntime>[];
    return widget.app.dashboard.runtimes
        .where((runtime) => runtime.connectorId == connectorId)
        .toList(growable: false)
      ..sort((left, right) {
        final byReady = (left.usable ? 0 : 1).compareTo(right.usable ? 0 : 1);
        if (byReady != 0) return byReady;
        final byName = left.sessionDisplayName.compareTo(
          right.sessionDisplayName,
        );
        return byName == 0 ? left.runtimeId.compareTo(right.runtimeId) : byName;
      });
  }

  DashboardRuntime? _firstUsableRuntime(String? connectorId) {
    for (final runtime in _runtimesFor(connectorId)) {
      if (runtime.usable) return runtime;
    }
    return null;
  }

  DashboardRuntime? _selectedRuntime() {
    final selected = _runtimeId;
    if (selected == null) return null;
    for (final runtime in _runtimesFor(_connectorId)) {
      if (runtime.runtimeId == selected) return runtime;
    }
    return null;
  }

  DashboardProject? _selectedProject() {
    final id = _projectId;
    if (id == null) return null;
    final project = widget.app.dashboard.projectById(id);
    return project?.connectorId == _connectorId ? project : null;
  }

  Future<void> _resolveHome(String connectorId) async {
    if (connectorId.isEmpty || _connectorById(connectorId)?.online != true) {
      return;
    }
    final generation = ++_homeGeneration;
    setState(() {
      _loadingHome = true;
      _error = null;
    });
    final path = await widget.app.resolveWorkspaceHome(connectorId);
    if (!mounted ||
        generation != _homeGeneration ||
        connectorId != _connectorId) {
      return;
    }
    setState(() {
      _loadingHome = false;
      if (path != null && path.isNotEmpty) {
        _homePath = path;
        if (_workspace == null || _workspace!.trim().isEmpty) {
          _workspace = path;
          _projectId = _matchingProject(connectorId, path)?.id;
        }
      } else if (widget.app.error != null) {
        _error = widget.app.error;
      }
    });
  }

  DashboardProject? _matchingProject(String connectorId, String path) {
    final normalized = _normalizePath(path);
    for (final project in widget.app.dashboard.projects) {
      if (project.connectorId != connectorId) continue;
      if (_normalizePath(project.workspacePath) == normalized) return project;
    }
    return null;
  }

  String _normalizePath(String value) {
    var path = value.trim().replaceAll('\\', '/');
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  String _pathBasename(String? value) {
    final path = _normalizePath(value ?? '');
    final parts = path
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? 'Home' : parts.last;
  }

  bool get _isHome {
    final home = _homePath;
    final workspace = _workspace;
    if (home == null || workspace == null) return false;
    return _normalizePath(home) == _normalizePath(workspace);
  }

  String get _workspaceName {
    final project = _selectedProject();
    if (widget.projectMode && project != null) return project.name;
    if (_isHome || _workspace == null || _workspace!.trim().isEmpty) {
      return 'Home 目录';
    }
    return _pathBasename(_workspace);
  }

  bool _capability(DashboardRuntime? runtime, String id) {
    if (runtime == null) return false;
    if (runtime.capabilities.isEmpty) return true;
    return runtime.capabilities[id] == true;
  }

  bool get _canAttach => _capability(_selectedRuntime(), 'runtime.attachment');

  bool get _canCreate {
    final connector = _connectorById(_connectorId);
    final runtime = _selectedRuntime();
    return !_creating &&
        connector?.online == true &&
        runtime?.usable == true &&
        _workspace?.trim().isNotEmpty == true;
  }

  List<RuntimeCommand> get _commands {
    final runtime = _selectedRuntime();
    return <RuntimeCommand>[
      if (_capability(runtime, 'session.goal'))
        const RuntimeCommand(
          id: 'goal',
          title: 'goal',
          description: '持续执行直到目标完成',
          enabled: true,
          acceptsArgs: true,
        ),
      if (_capability(runtime, 'session.planning'))
        const RuntimeCommand(
          id: 'plan',
          title: 'plan',
          description: '进入原生规划：先出计划、确认后执行',
          enabled: true,
          acceptsArgs: true,
        ),
    ];
  }

  Future<void> _selectTarget(_TargetChoice target) async {
    if (_creating) return;
    final connectorChanged = _connectorId != target.connectorId;
    setState(() {
      _connectorId = target.connectorId;
      _runtimeId = target.runtimeId;
      _error = null;
      if (connectorChanged) {
        _projectId = null;
        _workspace = null;
        _homePath = null;
      }
    });
    if (connectorChanged) {
      await _resolveHome(target.connectorId);
    }
  }

  Future<void> _chooseTarget() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final target = await showModalBottomSheet<_TargetChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TargetSelectionSheet(
        app: widget.app,
        connectorId: _connectorId,
        runtimeId: _runtimeId,
      ),
    );
    if (target != null) await _selectTarget(target);
  }

  Future<void> _chooseWorkspace() async {
    final connector = _connectorById(_connectorId);
    if (connector == null || _creating) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showModalBottomSheet<_WorkspaceChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _WorkspaceSelectionSheet(
        app: widget.app,
        connector: connector,
        projectMode: widget.projectMode,
        selectedPath: _workspace,
        homePath: _homePath,
      ),
    );
    if (!mounted || result == null) return;
    if (result.createProject) {
      final project = await showProjectEditorSheet(
        context,
        app: widget.app,
        initialConnectorId: connector.id,
      );
      if (!mounted || project == null) return;
      setState(() {
        _connectorId = project.connectorId;
        _runtimeId =
            _firstUsableRuntime(project.connectorId)?.runtimeId ?? _runtimeId;
        _projectId = project.id;
        _workspace = project.workspacePath;
        _error = null;
      });
      return;
    }
    setState(() {
      _workspace = result.path;
      _projectId =
          result.projectId ?? _matchingProject(connector.id, result.path)?.id;
      _error = null;
    });
  }

  Future<void> _copyDeviceId(String id) async {
    await Clipboard.setData(ClipboardData(text: id));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('设备 ID 已复制'),
        duration: Duration(milliseconds: 900),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _showDeviceMenu() async {
    final connector = _connectorById(_connectorId);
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
              _MenuRow(
                symbol: 'sparkles',
                title: '选择设备和 Agent',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_chooseTarget());
                },
              ),
              _MenuRow(
                symbol: 'folder',
                title: '选择工作目录',
                enabled: connector != null && !_creating,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_chooseWorkspace());
                },
              ),
              if (connector != null) ...<Widget>[
                Divider(height: 0.7, color: palette.stroke),
                _MenuRow(
                  symbol: 'info.circle',
                  title: '设备详情',
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    widget.onOpenDevice(connector.id);
                  },
                ),
                _MenuRow(
                  symbol: 'doc.on.doc',
                  title: '复制设备 ID',
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_copyDeviceId(connector.id));
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<bool> _create(
    String text,
    RuntimeCommand? command,
    List<ComposerAttachmentDraft> attachments,
  ) async {
    if (_creating) return false;
    final runtime = _selectedRuntime();
    final workspace = _workspace?.trim();
    if (runtime == null || workspace == null || workspace.isEmpty) {
      setState(() => _error = '请选择设备和可用的工作目录。');
      return false;
    }
    if (command != null && attachments.isNotEmpty) {
      setState(() => _error = '请填写附件对应的普通任务，或移除附件。');
      return false;
    }
    final content = command == null
        ? text.trim()
        : '/${command.id}${text.trim().isEmpty ? '' : ' ${text.trim()}'}';
    if (content.isEmpty && attachments.isEmpty) return false;

    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      var project = _selectedProject();
      project ??= _matchingProject(runtime.connectorId, workspace);
      project ??= await widget.app.createProject(
        connectorId: runtime.connectorId,
        name: _pathBasename(workspace),
        workspacePath: workspace,
      );
      if (project == null) {
        throw AppException(widget.app.error ?? '无法创建或选择工作目录对应的项目');
      }
      final session = await widget.app.createSession(
        runtime: runtime,
        project: project,
        workspacePath: workspace,
        content: content,
        attachments: attachments,
      );
      if (!mounted) return true;
      setState(() {
        _creating = false;
        _projectId = project!.id;
        _workspace = project.workspacePath;
      });
      widget.onCreated(session);
      return true;
    } on AppException catch (error) {
      if (mounted) {
        setState(() {
          _creating = false;
          _error = error.message;
        });
      }
      return false;
    } catch (error) {
      if (mounted) {
        setState(() {
          _creating = false;
          _error = '创建会话失败：$error';
        });
      }
      return false;
    }
  }

  Future<void> _pickAttachment({required bool imagesOnly}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await _composer.pickAttachments(imagesOnly: imagesOnly);
    if (!mounted || _composer.error == null) return;
    final message = _composer.error!;
    _composer.clearError();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('无法添加附件'),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('好'),
          ),
        ],
      ),
    );
  }

  SessionSummary _draftSession(DashboardRuntime? runtime) {
    return SessionSummary(
      id: 'new-session',
      connectorId: runtime?.connectorId ?? _connectorId ?? '',
      projectId: _projectId,
      runtimeId: runtime?.runtimeId ?? '',
      runtimeKind: runtime?.runtimeKind,
      runtimeName: runtime?.sessionDisplayName,
      externalSessionId: null,
      title: null,
      cwd: _workspace,
      status: SessionStatus.idle,
      takeover: true,
      connectorStatus:
          _connectorById(_connectorId)?.status ?? RuntimePresence.unknown,
      pinned: false,
      archived: false,
      unread: false,
      lastReadSeq: 0,
      updatedSeq: 0,
      lastActivityAt: null,
      sortAt: null,
      canRename: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final connector = _connectorById(_connectorId);
    final runtime = _selectedRuntime();
    return AnimatedBuilder(
      animation: widget.app,
      builder: (context, _) {
        return Column(
          children: <Widget>[
            SizedBox(height: padding.top),
            _NewSessionToolbar(
              onMenu: widget.onMenu,
              onWorkspace: connector == null || _creating
                  ? null
                  : _chooseWorkspace,
              onMenuAction: _creating ? null : _showDeviceMenu,
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Stack(
                    children: <Widget>[
                      _buildContent(
                        context,
                        connector: connector,
                        runtime: runtime,
                      ),
                      AnimatedBuilder(
                        animation: _composer,
                        builder: (context, _) {
                          if (!_composer.optionsOpen || _creating) {
                            return const SizedBox.shrink();
                          }
                          return Positioned.fill(
                            child: ComposerOptionsDrawer(
                              availableHeight: constraints.maxHeight,
                              onClose: _composer.closeOptions,
                              onPhotos: () =>
                                  unawaited(_pickAttachment(imagesOnly: true)),
                              onFiles: () =>
                                  unawaited(_pickAttachment(imagesOnly: false)),
                              onReload: () async {},
                              canAttach:
                                  _canAttach &&
                                  _composer.attachments.length < 5 &&
                                  !_composer.importing,
                            ),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildContent(
    BuildContext context, {
    required DashboardConnector? connector,
    required DashboardRuntime? runtime,
  }) {
    final connectorCount = widget.app.dashboard.connectors.length;
    final loadingDashboard =
        widget.app.refreshing && !widget.app.hasLoadedDashboard;
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportHeight = math.max(0.0, constraints.maxHeight - 48);
        final welcomeHeight = 152.0;
        final top = math.max(0.0, (viewportHeight - welcomeHeight) / 2);
        return Column(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(height: top),
                        _NewSessionWelcome(
                          deviceName: connector?.name ?? '选择设备',
                          agentName: runtime?.sessionDisplayName ?? 'Agent',
                          detailTemplate: _copyTemplate,
                          onChooseTarget: _chooseTarget,
                        ),
                        const SizedBox(height: 28),
                        _buildStatus(
                          context,
                          connector: connector,
                          runtime: runtime,
                          connectorsEmpty: connectorCount == 0,
                          loadingDashboard: loadingDashboard,
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            _buildComposerDock(context, connector: connector, runtime: runtime),
          ],
        );
      },
    );
  }

  Widget _buildStatus(
    BuildContext context, {
    required DashboardConnector? connector,
    required DashboardRuntime? runtime,
    required bool connectorsEmpty,
    required bool loadingDashboard,
  }) {
    final palette = context.palette;
    if (loadingDashboard && connectorsEmpty) {
      return Row(
        children: <Widget>[
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 1.7),
          ),
          const SizedBox(width: 10),
          Text(
            '正在查找设备…',
            style: TextStyle(color: palette.secondaryText, fontSize: 15),
          ),
        ],
      );
    }
    if (connectorsEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _StatusNotice(
            symbol: 'desktopcomputer',
            title: '还没有可用设备',
            detail: widget.app.error ?? '从侧栏添加设备，连接后即可开始。',
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: widget.onMenu, child: const Text('打开侧栏')),
        ],
      );
    }
    if (connector?.online != true) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _StatusNotice(
            symbol: 'wifi.slash',
            title: '目标设备离线',
            detail: '等待它重新连接，或选择其他在线设备。草稿会继续保留。',
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _chooseTarget, child: const Text('选择其他设备')),
        ],
      );
    }
    if (_loadingHome && _workspace == null) {
      return Row(
        children: <Widget>[
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 1.7),
          ),
          const SizedBox(width: 10),
          Text(
            '正在解析设备家目录…',
            style: TextStyle(color: palette.secondaryText, fontSize: 15),
          ),
        ],
      );
    }
    if (runtime == null || !runtime.usable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _StatusNotice(
            symbol: 'sparkles',
            title: '选择一个已就绪的 Agent',
            detail: '可在设备管理中配置或启动实例。',
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _chooseTarget,
            child: const Text('选择 Agent'),
          ),
        ],
      );
    }
    if (_creating) {
      return Row(
        children: <Widget>[
          const AppSymbol('arrow.up', size: 17),
          const SizedBox(width: 8),
          Text(
            '正在创建会话…',
            style: TextStyle(color: palette.secondaryText, fontSize: 15),
          ),
        ],
      );
    }
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _error!,
            style: TextStyle(color: palette.secondaryText, fontSize: 15),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _chooseTarget, child: const Text('检查运行目标')),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildComposerDock(
    BuildContext context, {
    required DashboardConnector? connector,
    required DashboardRuntime? runtime,
  }) {
    final palette = context.palette;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: connector == null || _creating
                      ? null
                      : _chooseWorkspace,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        AppSymbol(
                          'folder',
                          size: 14,
                          color: palette.secondaryText,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _workspaceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (_workspace?.isNotEmpty == true) ...<Widget>[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _workspace!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontFamily: 'Menlo',
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 5),
                        if (_loadingHome && _workspace == null)
                          const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 1.5),
                          )
                        else
                          AppSymbol(
                            'chevron.down',
                            size: 12,
                            color: palette.secondaryText,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SessionComposer(
              session: _draftSession(runtime),
              commands: _commands,
              sending: _creating,
              switchingTakeover: false,
              canQueueWhileBusy: false,
              controller: _composer,
              canAttach: _canAttach,
              canInterrupt: false,
              canChangeTakeover: false,
              showTakeover: false,
              enabled: _canCreate,
              placeholder: '询问 Agents',
              maximumEditorHeight: math.min(
                160,
                math.max(72, MediaQuery.sizeOf(context).height * 0.30),
              ),
              onSend: _create,
              onTakeover: (_) {},
              onInterrupt: () {},
              onRefresh: widget.app.refreshDashboard,
            ),
          ],
        ),
      ),
    );
  }
}

class _NewSessionToolbar extends StatelessWidget {
  const _NewSessionToolbar({
    required this.onMenu,
    required this.onWorkspace,
    required this.onMenuAction,
  });

  final VoidCallback onMenu;
  final VoidCallback? onWorkspace;
  final VoidCallback? onMenuAction;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Row(
        children: <Widget>[
          AppToolbarButton(
            symbol: 'sidebar.left',
            tooltip: '打开侧栏',
            iconSize: 22,
            onPressed: onMenu,
          ),
          const Spacer(),
          AppToolbarButton(
            symbol: 'folder',
            tooltip: '浏览文件',
            onPressed: onWorkspace,
          ),
          AppToolbarButton(
            symbol: 'ellipsis',
            tooltip: '设备操作',
            onPressed: onMenuAction,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _NewSessionWelcome extends StatelessWidget {
  const _NewSessionWelcome({
    required this.deviceName,
    required this.agentName,
    required this.detailTemplate,
    required this.onChooseTarget,
  });

  final String deviceName;
  final String agentName;
  final String detailTemplate;
  final VoidCallback onChooseTarget;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final detail = detailTemplate.replaceFirst('{agent}', agentName);
    final agentStart = detail.indexOf(agentName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const AppSymbol('sparkles', size: 28),
        const SizedBox(height: 12),
        InkWell(
          onTap: onChooseTarget,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.only(right: 24, bottom: 4),
            child: Text(
              deviceName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w700,
                height: 1.08,
                decoration: TextDecoration.underline,
                decorationThickness: 1.2,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: onChooseTarget,
          borderRadius: BorderRadius.circular(8),
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 17,
                height: 1.35,
              ),
              children: <InlineSpan>[
                TextSpan(text: detail.substring(0, math.max(0, agentStart))),
                TextSpan(
                  text: agentName,
                  style: const TextStyle(
                    decoration: TextDecoration.underline,
                    decorationThickness: 1.1,
                  ),
                ),
                TextSpan(
                  text: detail.substring(
                    math.min(
                      detail.length,
                      math.max(0, agentStart) + agentName.length,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusNotice extends StatelessWidget {
  const _StatusNotice({
    required this.symbol,
    required this.title,
    required this.detail,
  });

  final String symbol;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            AppSymbol(symbol, size: 17),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          detail,
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 13,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.symbol,
    required this.title,
    required this.onTap,
    this.enabled = true,
  });

  final String symbol;
  final String title;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: SizedBox(
          height: 50,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: <Widget>[
                AppSymbol(symbol, size: 19),
                const SizedBox(width: 13),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(color: palette.foreground, fontSize: 16),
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

class _TargetChoice {
  const _TargetChoice({required this.connectorId, required this.runtimeId});

  final String connectorId;
  final String runtimeId;
}

class _TargetSelectionSheet extends StatefulWidget {
  const _TargetSelectionSheet({
    required this.app,
    required this.connectorId,
    required this.runtimeId,
  });

  final AppController app;
  final String? connectorId;
  final String? runtimeId;

  @override
  State<_TargetSelectionSheet> createState() => _TargetSelectionSheetState();
}

class _TargetSelectionSheetState extends State<_TargetSelectionSheet> {
  String? _expandedConnectorId;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return FractionallySizedBox(
      heightFactor: 0.86,
      child: Material(
        color: palette.elevatedFill,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 52,
              child: Row(
                children: <Widget>[
                  const SizedBox(width: 52),
                  const Expanded(
                    child: Text(
                      '运行目标',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Tooltip(
                      message: '关闭',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: const Center(
                          child: AppSymbol('xmark', size: 19),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 0.7, color: palette.stroke),
            Expanded(
              child: AnimatedBuilder(
                animation: widget.app,
                builder: (context, _) {
                  final devices =
                      widget.app.dashboard.connectors.toList(growable: false)
                        ..sort((left, right) {
                          final byOnline = (left.online ? 0 : 1).compareTo(
                            right.online ? 0 : 1,
                          );
                          if (byOnline != 0) return byOnline;
                          return left.name.compareTo(right.name);
                        });
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: <Widget>[
                      if (devices.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: Center(
                            child: Text(
                              '暂无设备',
                              style: TextStyle(color: palette.secondaryText),
                            ),
                          ),
                        ),
                      for (final device in devices)
                        _TargetDeviceGroup(
                          device: device,
                          runtimes:
                              widget.app.dashboard.runtimes
                                  .where(
                                    (item) => item.connectorId == device.id,
                                  )
                                  .toList(growable: false)
                                ..sort((left, right) {
                                  final byReady = (left.usable ? 0 : 1)
                                      .compareTo(right.usable ? 0 : 1);
                                  if (byReady != 0) return byReady;
                                  return left.sessionDisplayName.compareTo(
                                    right.sessionDisplayName,
                                  );
                                }),
                          expanded: _expandedConnectorId == device.id,
                          selected:
                              widget.connectorId == device.id &&
                              widget.runtimeId != null,
                          selectedRuntimeId: widget.connectorId == device.id
                              ? widget.runtimeId
                              : null,
                          onToggle: () {
                            setState(() {
                              _expandedConnectorId =
                                  _expandedConnectorId == device.id
                                  ? null
                                  : device.id;
                            });
                          },
                          onChoose: (runtime) {
                            Navigator.of(context).pop(
                              _TargetChoice(
                                connectorId: device.id,
                                runtimeId: runtime.runtimeId,
                              ),
                            );
                          },
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TargetDeviceGroup extends StatelessWidget {
  const _TargetDeviceGroup({
    required this.device,
    required this.runtimes,
    required this.expanded,
    required this.selected,
    required this.selectedRuntimeId,
    required this.onToggle,
    required this.onChoose,
  });

  final DashboardConnector device;
  final List<DashboardRuntime> runtimes;
  final bool expanded;
  final bool selected;
  final String? selectedRuntimeId;
  final VoidCallback onToggle;
  final ValueChanged<DashboardRuntime> onChoose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: <Widget>[
            InkWell(
              onTap: onToggle,
              child: SizedBox(
                height: 58,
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
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              device.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              <String>[
                                if (device.deviceOs?.isNotEmpty == true)
                                  device.deviceOs!,
                                device.online ? 'Online' : 'Offline',
                              ].join(' · '),
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedRotation(
                        turns: expanded ? 0.25 : 0,
                        duration: const Duration(milliseconds: 160),
                        child: AppSymbol(
                          'chevron.right',
                          size: 13,
                          color: palette.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (expanded) ...<Widget>[
              Divider(height: 0.7, color: palette.stroke),
              if (!device.online)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '目标设备离线',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  ),
                )
              else if (runtimes.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '这台设备尚无已配置的 Agent。',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  ),
                )
              else
                for (var index = 0; index < runtimes.length; index++)
                  _RuntimeChoiceRow(
                    runtime: runtimes[index],
                    selected: selectedRuntimeId == runtimes[index].runtimeId,
                    onTap: () => onChoose(runtimes[index]),
                    showDivider: index < runtimes.length - 1,
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RuntimeChoiceRow extends StatelessWidget {
  const _RuntimeChoiceRow({
    required this.runtime,
    required this.selected,
    required this.onTap,
    required this.showDivider,
  });

  final DashboardRuntime runtime;
  final bool selected;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final detail = runtime.usable
        ? runtime.typeDisplayName
        : !runtime.configured
        ? '尚未配置'
        : !runtime.active
        ? '未启用'
        : '尚未就绪 · ${runtime.transportStatus}';
    return Opacity(
      opacity: runtime.usable ? 1 : 0.42,
      child: Column(
        children: <Widget>[
          InkWell(
            onTap: runtime.usable ? onTap : null,
            child: SizedBox(
              height: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            runtime.sessionDisplayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selected) const AppSymbol('checkmark.circle', size: 18),
                  ],
                ),
              ),
            ),
          ),
          if (showDivider)
            Divider(height: 0.7, indent: 16, color: palette.stroke),
        ],
      ),
    );
  }
}

class _WorkspaceChoice {
  const _WorkspaceChoice({
    required this.name,
    required this.path,
    this.projectId,
    this.createProject = false,
  });

  final String name;
  final String path;
  final String? projectId;
  final bool createProject;
}

class _WorkspaceSelectionSheet extends StatelessWidget {
  const _WorkspaceSelectionSheet({
    required this.app,
    required this.connector,
    required this.projectMode,
    required this.selectedPath,
    required this.homePath,
  });

  final AppController app;
  final DashboardConnector connector;
  final bool projectMode;
  final String? selectedPath;
  final String? homePath;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final projects =
        app.dashboard.projects
            .where((project) => project.connectorId == connector.id)
            .toList(growable: false)
          ..sort((left, right) => left.name.compareTo(right.name));
    final directories = <({String name, String path})>[];
    final seen = <String>{};
    if (homePath?.trim().isNotEmpty == true) {
      seen.add(_key(homePath!));
    }
    for (final project in projects) {
      if (seen.add(_key(project.workspacePath))) {
        directories.add((name: project.name, path: project.workspacePath));
      }
    }
    for (final session in app.dashboard.sessions) {
      if (session.connectorId != connector.id) continue;
      final cwd = session.cwd;
      if (cwd == null || cwd.trim().isEmpty || !seen.add(_key(cwd))) continue;
      directories.add((name: _workspaceBase(cwd), path: cwd));
    }

    return FractionallySizedBox(
      heightFactor: 0.82,
      child: Material(
        color: palette.elevatedFill,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 52,
              child: Row(
                children: <Widget>[
                  const SizedBox(width: 52),
                  Expanded(
                    child: Text(
                      projectMode ? '选择项目' : '选择工作目录',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Tooltip(
                      message: '关闭',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: const Center(
                          child: AppSymbol('xmark', size: 19),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 0.7, color: palette.stroke),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
                    child: Row(
                      children: <Widget>[
                        AppSymbol('desktopcomputer', size: 17),
                        const SizedBox(width: 9),
                        Text(
                          connector.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _WorkspaceRow(
                    symbol: 'folder',
                    name: 'Home 目录',
                    path: homePath ?? '正在解析设备家目录…',
                    selected:
                        homePath != null &&
                        _key(selectedPath ?? '') == _key(homePath!),
                    enabled: homePath != null,
                    onTap: () => Navigator.of(context).pop(
                      _WorkspaceChoice(
                        name: 'Home 目录',
                        path: homePath!,
                        projectId: _matchingProject(
                          app,
                          connector.id,
                          homePath!,
                        )?.id,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (projectMode)
                    for (final project in projects)
                      _WorkspaceRow(
                        symbol: 'folder',
                        name: project.name,
                        path: project.workspacePath,
                        selected:
                            _key(selectedPath ?? '') ==
                            _key(project.workspacePath),
                        onTap: () => Navigator.of(context).pop(
                          _WorkspaceChoice(
                            name: project.name,
                            path: project.workspacePath,
                            projectId: project.id,
                          ),
                        ),
                      )
                  else
                    for (final directory in directories)
                      _WorkspaceRow(
                        symbol: 'folder',
                        name: directory.name,
                        path: directory.path,
                        selected:
                            _key(selectedPath ?? '') == _key(directory.path),
                        onTap: () => Navigator.of(context).pop(
                          _WorkspaceChoice(
                            name: directory.name,
                            path: directory.path,
                            projectId: _matchingProject(
                              app,
                              connector.id,
                              directory.path,
                            )?.id,
                          ),
                        ),
                      ),
                  if (projectMode) ...<Widget>[
                    const SizedBox(height: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.of(context).pop(
                        const _WorkspaceChoice(
                          name: '',
                          path: '',
                          createProject: true,
                        ),
                      ),
                      child: const SizedBox(
                        height: 50,
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: <Widget>[
                              AppSymbol('folder', size: 18),
                              SizedBox(width: 10),
                              Text(
                                '创建项目',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _key(String value) {
    var path = value.trim().replaceAll('\\', '/');
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  static String _workspaceBase(String path) {
    final key = _key(path);
    final parts = key
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? '工作目录' : parts.last;
  }

  static DashboardProject? _matchingProject(
    AppController app,
    String connectorId,
    String path,
  ) {
    final key = _key(path);
    for (final project in app.dashboard.projects) {
      if (project.connectorId == connectorId &&
          _key(project.workspacePath) == key) {
        return project;
      }
    }
    return null;
  }
}

class _WorkspaceRow extends StatelessWidget {
  const _WorkspaceRow({
    required this.symbol,
    required this.name,
    required this.path,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final String symbol;
  final String name;
  final String path;
  final bool selected;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
          child: Row(
            children: <Widget>[
              AppSymbol(symbol, size: 18),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      path,
                      maxLines: 2,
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
              if (selected) ...<Widget>[
                const SizedBox(width: 8),
                const AppSymbol('checkmark.circle', size: 18),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
