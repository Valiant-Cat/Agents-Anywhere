import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/network/api_client.dart';
import '../../core/session_extensions.dart';
import '../../core/theme/app_theme.dart';
import '../../core/workspace_path.dart';
import '../../widgets/app_symbol.dart';
import 'chat_controller.dart';
import 'composer_options_drawer.dart';
import 'session_goal_panel.dart';
import 'session_interaction_dock.dart';
import 'session_message_queue_panel.dart';
import 'session_planning_panel.dart';
import 'session_runtime_controls.dart';
import 'session_composer.dart';
import 'timeline_presentation.dart';
import 'timeline_widgets.dart';
import 'workspace_file_preview.dart';
import 'workspace_files_sheet.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.app,
    required this.session,
    required this.onMenu,
    required this.onOpenDevice,
  });

  final AppController app;
  final SessionSummary session;
  final VoidCallback onMenu;
  final ValueChanged<String> onOpenDevice;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final ChatController _controller;
  final SessionComposerController _composer = SessionComposerController();
  final ScrollController _scroll = ScrollController();
  final Set<String> _expandedFolds = <String>{};
  Timer? _openingDelay;
  int _lastVisibleCount = 0;
  bool _lastShowsTyping = false;
  bool _didInitialPosition = false;
  bool _loadingOlderFromView = false;
  String? _lastPlanReviewKey;
  bool _goalReplacementDialogOpen = false;

  @override
  void initState() {
    super.initState();
    _controller = ChatController(
      api: widget.app.api!,
      app: widget.app,
      sessionId: widget.session.id,
      initialSession: widget.session,
    )..addListener(_onControllerChanged);
    _scroll.addListener(_handleScroll);
    _lastVisibleCount = _visibleItems(_controller.items).length;
    _lastShowsTyping = _controller.showsAssistantTypingIndicator;
    // Match the Swift drawer settlement interval before beginning the live
    // connection, so the navigation transform and first skeleton do not race.
    _openingDelay = Timer(const Duration(milliseconds: 120), () {
      if (mounted) unawaited(_controller.load());
    });
  }

  @override
  void dispose() {
    _openingDelay?.cancel();
    _scroll
      ..removeListener(_handleScroll)
      ..dispose();
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    _composer.dispose();
    super.dispose();
  }

  bool get _isNearBottom {
    if (!_scroll.hasClients) return true;
    final position = _scroll.position;
    return position.maxScrollExtent - position.pixels < 120;
  }

  List<TimelineEntry> _visibleItems(List<TimelineEntry> source) {
    final planning = _controller.planning;
    final documents = _controller.planDocuments;
    return source
        .where(
          (item) =>
              !item.isHidden &&
              !item.isTurnBoundary &&
              (item.displayText.trim().isNotEmpty ||
                  item.attachments.isNotEmpty ||
                  item.isLocal) &&
              !_isPlanEcho(item, planning, documents),
        )
        .toList(growable: false);
  }

  bool _isPlanEcho(
    TimelineEntry item,
    PlanningState? planning,
    List<PlanDocument> documents,
  ) {
    if (item.role != 'system') return false;
    final text = item.displayText.trim();
    if (text.isEmpty) return false;
    final draft = planning?.draft?.content.trim();
    if (draft != null && draft.isNotEmpty && draft.startsWith(text)) {
      return true;
    }
    final hash = PlanTimeline.contentHash(item.displayText);
    return documents.any(
      (document) =>
          document.contentHash == hash ||
          (document.markdown.isNotEmpty && document.markdown.trim() == text),
    );
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final planReview = _controller.planReviewTarget;
    final planReviewKey = planReview == null
        ? null
        : '${planReview.epoch}:${planReview.review?.planId}:'
              '${planReview.review?.planRevision}:${planReview.review?.contentHash}';
    if (planReviewKey != _lastPlanReviewKey) {
      _lastPlanReviewKey = planReviewKey;
      if (planReviewKey != null) {
        FocusManager.instance.primaryFocus?.unfocus();
        _composer.closeOptions();
      }
    }
    if (_controller.goalReplacementText != null &&
        !_goalReplacementDialogOpen) {
      _goalReplacementDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_showGoalReplacementDialog());
      });
    }
    final visibleCount = _visibleItems(_controller.items).length;
    final showsTyping = _controller.showsAssistantTypingIndicator;
    final changed =
        visibleCount != _lastVisibleCount || showsTyping != _lastShowsTyping;
    _lastVisibleCount = visibleCount;
    _lastShowsTyping = showsTyping;
    if (!_controller.openingReady) {
      setState(() {});
      return;
    }
    if (!_didInitialPosition) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _positionInitial();
      });
      setState(() {});
      return;
    }
    if (changed && _isNearBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _animateToBottom();
      });
    }
    setState(() {});
  }

  void _positionInitial() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    final target = position.maxScrollExtent;
    if (target > 0) position.jumpTo(target);
    setState(() => _didInitialPosition = true);
    if (position.maxScrollExtent < 260 && _controller.hasOlder) {
      unawaited(_loadOlderPreservingPosition());
    }
  }

  void _animateToBottom() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    if ((position.maxScrollExtent - position.pixels).abs() < 4) return;
    _scroll.animateTo(
      position.maxScrollExtent,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleScroll() {
    if (!mounted ||
        !_scroll.hasClients ||
        !_controller.openingReady ||
        !_controller.hasOlder ||
        _controller.loadingOlder ||
        _loadingOlderFromView) {
      return;
    }
    if (_scroll.position.pixels < 280) {
      unawaited(_loadOlderPreservingPosition());
    }
  }

  Future<void> _loadOlderPreservingPosition() async {
    if (_loadingOlderFromView ||
        _controller.loadingOlder ||
        !_controller.hasOlder ||
        !_scroll.hasClients) {
      return;
    }
    _loadingOlderFromView = true;
    final oldMax = _scroll.position.maxScrollExtent;
    final oldPixels = _scroll.position.pixels;
    try {
      await _controller.loadOlder();
    } finally {
      _loadingOlderFromView = false;
    }
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final target = (oldPixels + (position.maxScrollExtent - oldMax))
          .clamp(0.0, position.maxScrollExtent)
          .toDouble();
      position.jumpTo(target);
      if (target < 280 && _controller.hasOlder) {
        unawaited(_loadOlderPreservingPosition());
      }
    });
  }

  void _composerExpansionChanged(bool expanded) {
    if (!expanded || !_didInitialPosition) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isNearBottom) _animateToBottom();
    });
  }

  String? _deviceName(SessionSummary session) {
    return widget.app.dashboard.connectorById(session.connectorId)?.name;
  }

  _ChatHeaderStatus? _headerStatus(SessionSummary session) {
    if (session.connectorStatus == RuntimePresence.offline) {
      return const _ChatHeaderStatus(
        title: '设备离线',
        symbol: 'desktopcomputer',
        isProgress: false,
      );
    }
    if (_controller.reconnecting) {
      return const _ChatHeaderStatus(
        title: '正在重连…',
        symbol: 'arrow.clockwise',
        isProgress: true,
      );
    }
    if (_controller.connecting) {
      return const _ChatHeaderStatus(
        title: '正在连接…',
        symbol: 'network',
        isProgress: true,
      );
    }
    if (_controller.syncing) {
      return const _ChatHeaderStatus(
        title: '正在同步会话状态…',
        symbol: 'info.circle',
        isProgress: true,
      );
    }
    if (_controller.status == SessionStatus.stopping) {
      return const _ChatHeaderStatus(
        title: '正在停止…',
        symbol: 'info.circle',
        isProgress: true,
      );
    }
    if (_controller.status == SessionStatus.waitingApproval) {
      return const _ChatHeaderStatus(
        title: '等待回应',
        symbol: 'hand.raised',
        isProgress: false,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final session = _controller.session ?? widget.session;
        final status = _headerStatus(session);
        final deviceName = _deviceName(session);
        final subtitle = <String>[
          session.runtimeName?.trim().isNotEmpty == true
              ? session.runtimeName!.trim()
              : session.runtimeKind?.trim().isNotEmpty == true
              ? session.runtimeKind!.trim()
              : 'Agent',
          if (deviceName?.trim().isNotEmpty == true) deviceName!.trim(),
        ].join(' · ');
        final bottomInset = MediaQuery.paddingOf(context).bottom;

        return Scaffold(
          backgroundColor: context.palette.background,
          resizeToAvoidBottomInset: true,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: <Widget>[
                _ChatToolbar(
                  title: session.displayTitle,
                  subtitle: subtitle,
                  status: status,
                  onMenu: widget.onMenu,
                  onFiles: session.cwd?.trim().isNotEmpty == true
                      ? () => _showWorkspaceFiles(session)
                      : null,
                  onMore: _showSessionMenu,
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return Stack(
                        children: <Widget>[
                          Column(
                            children: <Widget>[
                              Expanded(
                                child: _controller.openingReady
                                    ? _buildTimeline(context)
                                    : _SessionChatOpeningView(
                                        error: _controller.openingError,
                                        bottomInset: bottomInset,
                                        onRetry: _controller.load,
                                      ),
                              ),
                              if (_controller.openingReady)
                                _buildSessionDock(
                                  context,
                                  session,
                                  constraints,
                                ),
                            ],
                          ),
                          if (_controller.openingReady &&
                              (!session.takeover || _controller.error != null))
                            Positioned(
                              top: 8,
                              left: 16,
                              right: 16,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (!session.takeover)
                                    _TakeoverPill(
                                      busy: _controller.switchingTakeover,
                                      onPressed: _controller.canChangeTakeover
                                          ? () => unawaited(
                                              _requestTakeover(true),
                                            )
                                          : null,
                                    ),
                                  if (!session.takeover &&
                                      _controller.error != null)
                                    const SizedBox(height: 6),
                                  if (_controller.error != null)
                                    _ChatErrorToast(
                                      message: _controller.error!,
                                      onRetry: _controller.refresh,
                                      onDismiss: _controller.clearError,
                                    ),
                                ],
                              ),
                            ),
                          if (_controller.openingReady)
                            AnimatedBuilder(
                              animation: _composer,
                              builder: (context, _) {
                                if (!_composer.optionsOpen) {
                                  return const SizedBox.shrink();
                                }
                                return Positioned.fill(
                                  child: ComposerOptionsDrawer(
                                    availableHeight: constraints.maxHeight,
                                    onClose: _composer.closeOptions,
                                    onPhotos: () => unawaited(
                                      _pickAttachment(imagesOnly: true),
                                    ),
                                    onFiles: () => unawaited(
                                      _pickAttachment(imagesOnly: false),
                                    ),
                                    onReload: _controller.loadCatalogs,
                                    catalogs: _controller.catalogs,
                                    onApplySelection:
                                        _controller.updateSelections,
                                    canAttach:
                                        _controller.canAttach &&
                                        _composer.attachments.length < 5 &&
                                        !_composer.importing,
                                    isLoading: _controller.catalogsLoading,
                                    loadingError: _controller.catalogsError,
                                    takeover: session.takeover,
                                    canChangeTakeover:
                                        _controller.canChangeTakeover,
                                    takeoverBusy: _controller.switchingTakeover,
                                    onTakeoverChanged: (value) =>
                                        unawaited(_requestTakeover(value)),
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
      },
    );
  }

  Widget _buildSessionDock(
    BuildContext context,
    SessionSummary session,
    BoxConstraints constraints,
  ) {
    final planReview = _controller.planReviewTarget;
    return SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppMetrics.maximumContentWidth,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SessionInteractionDock(controller: _controller),
              SessionRuntimeControls(controller: _controller),
              if (planReview != null)
                SessionPlanReviewPanel(
                  key: ValueKey<String>(
                    '${planReview.epoch}:${planReview.review?.planId}:'
                    '${planReview.review?.planRevision}:'
                    '${planReview.review?.contentHash}',
                  ),
                  controller: _controller,
                  target: planReview,
                ),
              SessionGoalPanel(controller: _controller),
              SessionMessageQueuePanel(controller: _controller),
              if (planReview == null)
                SessionComposer(
                  session: session,
                  commands: _controller.commands,
                  sending: _controller.sending,
                  switchingTakeover: _controller.switchingTakeover,
                  canQueueWhileBusy: _controller.queueMode,
                  controller: _composer,
                  canAttach: _controller.canAttach,
                  canInterrupt: _controller.canInterrupt,
                  canChangeTakeover: _controller.canChangeTakeover,
                  showTakeover: true,
                  goalMode: _controller.goalMode,
                  onCancelGoalMode: _controller.cancelGoalMode,
                  placeholder: '询问 Agents',
                  maximumEditorHeight: math.min(
                    160,
                    math.max(72, constraints.maxHeight * 0.30),
                  ),
                  onSend: (text, command, attachments) => _controller.send(
                    text,
                    command: command,
                    attachments: attachments,
                  ),
                  onTakeover: (value) => unawaited(_requestTakeover(value)),
                  onInterrupt: () => unawaited(_confirmInterrupt()),
                  onRefresh: _controller.refresh,
                  onExpansionChanged: _composerExpansionChanged,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showGoalReplacementDialog() async {
    if (!mounted) return;
    final objective = _controller.goalReplacementText ?? '';
    final replace = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('替换当前目标？'),
        content: Text(objective),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('替换目标'),
          ),
        ],
      ),
    );
    if (replace == true) {
      final applied = await _controller.confirmGoalReplacement();
      if (applied) _composer.clearRecordedSubmission();
    } else {
      _controller.cancelGoalReplacement();
    }
    _goalReplacementDialogOpen = false;
  }

  Widget _buildTimeline(BuildContext context) {
    final visible = _visibleItems(_controller.items);
    final showsTyping = _controller.showsAssistantTypingIndicator;
    final showsElapsed = _controller.showsActiveTaskElapsed;
    final activeStartedAt = _controller.activeStartedAt;
    final planning = _controller.planning;
    final documents = _controller.planDocuments;
    final latestRevisions = PlanTimeline.latestRevisions(documents);
    final timelineNotices = _controller.visibleNotices
        .where((draft) => !draft.blocksSession)
        .toList(growable: false);
    final interactionTargets = <String>{
      for (final draft in timelineNotices)
        if (draft.notice.timelineTargetId != null)
          draft.notice.timelineTargetId!,
    };
    final groups = TimelineGrouping.groups(
      visible,
      interactionTargets: interactionTargets,
    );
    final placement = _planPlacement(groups, documents);
    final actions = TimelineTurnActions.build(
      groups,
      suppressLatest: _controller.status.isBusy,
      hasPendingUserMessage: _controller.items.any(
        (item) => item.isLocal && item.isUser,
      ),
    );
    final visibleIds = <String>{for (final item in visible) item.id};
    final noticesByRow = <String, List<NoticeDraft>>{};
    final trailingNotices = <NoticeDraft>[];
    for (final draft in timelineNotices) {
      final target = draft.notice.timelineTargetId;
      if (target != null && visibleIds.contains(target)) {
        noticesByRow.putIfAbsent(target, () => <NoticeDraft>[]).add(draft);
      } else {
        trailingNotices.add(draft);
      }
    }
    final blocks = <Widget>[
      _buildHistoryLead(context, hasVisibleItems: visible.isNotEmpty),
      for (final group in groups) ...<Widget>[
        for (final plan in placement.before[group.id] ?? const <PlanDocument>[])
          SessionPlanTimelineEntry(
            plan: plan,
            latestRevision: latestRevisions[plan.planId] ?? plan.revision,
            status: PlanTimeline.status(planning, plan),
            onRead: (value) => unawaited(showPlanReaderSheet(context, value)),
          ),
        _buildTimelineGroup(
          context,
          group,
          noticesByRow: noticesByRow,
          turnAction: actions[group.id],
        ),
      ],
      for (final plan in placement.end)
        SessionPlanTimelineEntry(
          plan: plan,
          latestRevision: latestRevisions[plan.planId] ?? plan.revision,
          status: PlanTimeline.status(planning, plan),
          onRead: (value) => unawaited(showPlanReaderSheet(context, value)),
        ),
      if (showsTyping)
        const _AssistantTypingIndicator()
      else if (showsElapsed && activeStartedAt != null)
        _AssistantTaskElapsedIndicator(startedAt: activeStartedAt),
      SessionPlanningPanel(controller: _controller),
      for (final notice in trailingNotices)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SessionInteractionCard(controller: _controller, draft: notice),
        ),
      const SizedBox(height: 12),
    ];
    final showEmpty =
        visible.isEmpty &&
        !showsTyping &&
        planning?.draft == null &&
        documents.isEmpty &&
        timelineNotices.isEmpty;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Stack(
        children: <Widget>[
          Opacity(
            opacity: _didInitialPosition ? 1 : 0,
            child: ListView.builder(
              controller: _scroll,
              primary: false,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
              itemCount: blocks.length,
              itemBuilder: (context, index) => blocks[index],
            ),
          ),
          if (showEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: Text(
                    '在这里继续你的任务',
                    style: TextStyle(
                      color: context.palette.secondaryText,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTimelineGroup(
    BuildContext context,
    TimelineGroup group, {
    required Map<String, List<NoticeDraft>> noticesByRow,
    TimelineTurnAction? turnAction,
  }) {
    final groupExpanded = _expandedFolds.contains('group:${group.id}');
    Widget buildRows(BuildContext rowContext) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var index = 0; index < group.rows.length; index++) ...<Widget>[
            _buildEntry(rowContext, group.rows[index]),
            for (final notice
                in noticesByRow[group.rows[index].id] ?? const <NoticeDraft>[])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SessionInteractionCard(
                  controller: _controller,
                  draft: notice,
                ),
              ),
            if (index != group.rows.length - 1) const SizedBox(height: 2),
          ],
        ],
      );
    }

    final groupContent = TimelineGroupView(
      group: group,
      expanded: groupExpanded,
      onToggle: () => _toggleFold('group:${group.id}'),
      builder: buildRows,
    );
    if (turnAction == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: groupContent,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          groupContent,
          const SizedBox(height: 4),
          TimelineTurnReviewFooter(
            action: turnAction,
            root: _controller.session?.cwd,
            hasOlderItems: _controller.hasOlder,
            onOpenFile: (path) => unawaited(
              _openWorkspaceFile(_controller.session ?? widget.session, path),
            ),
          ),
          if (turnAction.replies.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            TimelineTurnActionsBar(action: turnAction),
          ],
        ],
      ),
    );
  }

  void _toggleFold(String id) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (!_expandedFolds.add(id)) _expandedFolds.remove(id);
    });
  }

  Widget _buildHistoryLead(
    BuildContext context, {
    required bool hasVisibleItems,
  }) {
    if (!_controller.hasOlder && !hasVisibleItems) {
      return const SizedBox.shrink();
    }
    if (_controller.loadingOlder) {
      return SizedBox(
        height: 44,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 1.6),
            ),
            const SizedBox(width: 8),
            Text(
              '正在加载较早的消息…',
              style: TextStyle(
                color: context.palette.secondaryText,
                fontSize: 13,
              ),
            ),
          ],
        ),
      );
    }
    if (_controller.hasOlder) {
      return SizedBox(
        height: 44,
        child: Center(
          child: TextButton(
            onPressed: () => unawaited(_loadOlderPreservingPosition()),
            child: const Text('加载较早的消息'),
          ),
        ),
      );
    }
    return SizedBox(
      height: 44,
      child: Center(
        child: Text(
          '已到达会话开头',
          style: TextStyle(color: context.palette.secondaryText, fontSize: 13),
        ),
      ),
    );
  }

  ({Map<String, List<PlanDocument>> before, List<PlanDocument> end})
  _planPlacement(List<TimelineGroup> groups, List<PlanDocument> documents) {
    final userTimes = <({String id, DateTime? at})>[
      for (final group in groups)
        if (group.rows.where((row) => row.isUser).isNotEmpty)
          (
            id: group.id,
            at: group.rows
                .where((row) => row.isUser && row.createdAt != null)
                .map((row) => row.createdAt!)
                .fold<DateTime?>(
                  null,
                  (current, value) => current == null || value.isBefore(current)
                      ? value
                      : current,
                ),
          ),
    ];
    final ordered = documents.toList(growable: false)
      ..sort((left, right) {
        final leftAt = left.createdAt;
        final rightAt = right.createdAt;
        if (leftAt != null && rightAt != null && leftAt != rightAt) {
          return leftAt.compareTo(rightAt);
        }
        if (leftAt != null && rightAt == null) return -1;
        if (leftAt == null && rightAt != null) return 1;
        return left.revision.compareTo(right.revision);
      });
    final before = <String, List<PlanDocument>>{};
    final end = <PlanDocument>[];
    for (final document in ordered) {
      final createdAt = document.createdAt;
      String? targetId;
      if (createdAt != null) {
        for (final user in userTimes) {
          if (user.at != null && user.at!.isAfter(createdAt)) {
            targetId = user.id;
            break;
          }
        }
      }
      if (targetId == null) {
        end.add(document);
      } else {
        before.putIfAbsent(targetId, () => <PlanDocument>[]).add(document);
      }
    }
    return (before: before, end: end);
  }

  Widget _buildEntry(BuildContext context, TimelineEntry entry) {
    final session = _controller.session ?? widget.session;
    if (entry.type == 'message' || entry.isLocal) {
      return TimelineMessageRow(
        entry: entry,
        api: widget.app.api!,
        session: session,
        onRetry: () => _showDeliveryIssue(entry),
        onOpenImage: (attachment) => _openImagePreview(attachment),
        onOpenFile: (path) => unawaited(_openWorkspaceFile(session, path)),
      );
    }
    return TimelineEventView(
      entry: entry,
      cwd: _controller.session?.cwd,
      expanded: _expandedFolds.contains(entry.id),
      onToggle: () => _toggleFold(entry.id),
      onOpenFile: (path) => unawaited(
        _openWorkspaceFile(_controller.session ?? widget.session, path),
      ),
      buildMarkdown: (text, compact) => _AssistantMarkdown(
        text: text,
        api: widget.app.api!,
        compact: compact,
        session: session,
        onOpenFile: (path) => unawaited(_openWorkspaceFile(session, path)),
      ),
    );
  }

  Future<void> _requestTakeover(bool enabled) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(enabled ? '接管此会话？' : '取消接管？'),
        content: Text(enabled ? '接管后，你可以从这台设备继续向智能体发送消息。' : '取消接管后，此会话将恢复为只读。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(enabled ? '接管' : '取消接管'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _controller.setTakeover(enabled);
  }

  Future<void> _confirmInterrupt() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('停止当前任务？'),
        content: const Text('智能体将停止继续执行，已经产生的内容会保留。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('停止'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _controller.interrupt();
  }

  Future<void> _showDeliveryIssue(TimelineEntry entry) async {
    final state = entry.effectiveDeliveryState;
    if (state != DeliveryState.failed &&
        state != DeliveryState.accepted &&
        state != DeliveryState.uncertain) {
      return;
    }
    final message = switch (state) {
      DeliveryState.failed =>
        entry.localFailure?.trim().isNotEmpty == true
            ? entry.localFailure!
            : '这次发送没有得到服务器确认。',
      DeliveryState.accepted => '消息已提交，但会话记录还没有同步确认。若其他端始终没有这条消息，可以移除这条本地记录。',
      DeliveryState.uncertain =>
        '发送结果尚未确认，草稿已保留。请先检查会话是否已收到消息；移除记录后再次发送可能产生重复消息。',
      _ => '',
    };
    final action = await showDialog<_DeliveryAction>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(state == DeliveryState.failed ? '消息未发送' : '发送状态待确认'),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
          if (entry.isLocal)
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_DeliveryAction.remove),
              child: const Text('移除记录'),
            ),
          if (state == DeliveryState.failed)
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_DeliveryAction.retry),
              child: const Text('重试'),
            ),
        ],
      ),
    );
    if (action == _DeliveryAction.retry) {
      await _controller.retry(entry);
    } else if (action == _DeliveryAction.remove) {
      _controller.dismissLocal(entry);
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

  Future<void> _showSessionMenu() async {
    final session = _controller.session ?? widget.session;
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
              _BottomMenuRow(
                symbol: 'info.circle',
                title: '会话详情与导出',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _showSessionDetails(session);
                },
              ),
              _BottomMenuRow(
                symbol: 'number',
                title: '复制会话 ID',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await Clipboard.setData(ClipboardData(text: session.id));
                  if (!mounted) return;
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(
                      content: Text('会话 ID 已复制'),
                      duration: Duration(milliseconds: 900),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
              Divider(height: 0.7, color: palette.stroke),
              _BottomMenuRow(
                symbol: 'desktopcomputer',
                title: '查看设备',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onOpenDevice(session.connectorId);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showSessionDetails(SessionSummary session) async {
    final palette = context.palette;
    final device =
        widget.app.dashboard.connectorById(session.connectorId)?.name ??
        session.connectorId;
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
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: 52,
                  child: Row(
                    children: <Widget>[
                      const SizedBox(width: 52),
                      const Expanded(
                        child: Text(
                          '会话详情与导出',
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
                            onTap: () => Navigator.of(sheetContext).pop(),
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
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                    children: <Widget>[
                      _DetailRow(label: '会话名称', value: session.displayTitle),
                      _DetailRow(label: '会话 ID', value: session.id),
                      _DetailRow(label: '运行设备', value: device),
                      _DetailRow(
                        label: 'Agent',
                        value:
                            session.runtimeName ??
                            session.runtimeKind ??
                            'Agent',
                      ),
                      _DetailRow(
                        label: '工作目录',
                        value: session.cwd ?? '未设置',
                        monospace: true,
                      ),
                      _DetailRow(label: '状态', value: session.statusLabel),
                      const SizedBox(height: 18),
                      AppGlassButton(
                        title: '复制会话摘要',
                        symbol: 'doc.on.doc',
                        onPressed: () async {
                          final summary = _exportTimeline(session);
                          await Clipboard.setData(ClipboardData(text: summary));
                          if (sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          }
                          if (!mounted) return;
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(
                              content: Text('会话摘要已复制'),
                              duration: Duration(milliseconds: 900),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _exportTimeline(SessionSummary session) {
    final buffer = StringBuffer()
      ..writeln('# ${session.displayTitle}')
      ..writeln('会话 ID：${session.id}')
      ..writeln();
    for (final entry in _visibleItems(_controller.items)) {
      if (entry.type == 'marker' || entry.type == 'system') {
        buffer
          ..writeln('---')
          ..writeln(entry.displayText)
          ..writeln();
        continue;
      }
      if (entry.isTool || entry.isReasoning) {
        buffer
          ..writeln('> ${entry.displayText}')
          ..writeln();
        continue;
      }
      if (entry.displayText.trim().isNotEmpty) {
        final heading = entry.isUser ? '用户' : 'Agent';
        buffer
          ..writeln('## $heading')
          ..writeln(entry.displayText.trim())
          ..writeln();
      }
      for (final attachment in entry.attachments) {
        buffer.writeln('- 附件：${attachment.name}');
      }
      if (entry.attachments.isNotEmpty) buffer.writeln();
    }
    return buffer.toString().trim();
  }

  Future<void> _showWorkspaceFiles(SessionSummary session) async {
    final connectorId = session.connectorId;
    final root = session.cwd;
    final api = widget.app.api;
    if (root == null || root.trim().isEmpty || api == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await showWorkspaceFilesSheet(
      context,
      api: api,
      connectorId: connectorId,
      root: root,
      deviceName:
          widget.app.dashboard.connectorById(connectorId)?.name ?? connectorId,
      canRead: session.connectorStatus == RuntimePresence.online,
    );
  }

  Future<void> _openWorkspaceFile(SessionSummary session, String path) async {
    final root = session.cwd;
    final api = widget.app.api;
    if (root == null || root.trim().isEmpty || api == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await showWorkspaceFilePreview(
      context,
      api: api,
      connectorId: session.connectorId,
      root: root,
      path: path,
      canRead: session.connectorStatus == RuntimePresence.online,
    );
  }

  Future<void> _openImagePreview(TimelineAttachment attachment) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final api = widget.app.api;
    if (api == null) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭图片预览',
      barrierColor: Colors.black,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, _) {
        return _ImagePreviewOverlay(attachment: attachment, api: api);
      },
      transitionBuilder: (context, animation, _, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    );
  }
}

enum _DeliveryAction { retry, remove }

class _ChatHeaderStatus {
  const _ChatHeaderStatus({
    required this.title,
    required this.symbol,
    required this.isProgress,
  });

  final String title;
  final String symbol;
  final bool isProgress;
}

class _ChatToolbar extends StatelessWidget {
  const _ChatToolbar({
    required this.title,
    required this.subtitle,
    required this.status,
    required this.onMenu,
    required this.onFiles,
    required this.onMore,
  });

  final String title;
  final String subtitle;
  final _ChatHeaderStatus? status;
  final VoidCallback onMenu;
  final VoidCallback? onFiles;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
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
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 1),
                  SizedBox(
                    height: 16,
                    child: Row(
                      children: <Widget>[
                        if (status != null) ...<Widget>[
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: Center(
                              child: status!.isProgress
                                  ? SizedBox(
                                      width: 11,
                                      height: 11,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.5,
                                        color: palette.foreground,
                                      ),
                                    )
                                  : AppSymbol(
                                      status!.symbol,
                                      size: 12,
                                      color: palette.foreground,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            status?.title ?? subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: status == null
                                  ? palette.secondaryText
                                  : palette.foreground,
                              fontSize: 12.5,
                              height: 16 / 12.5,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          AppToolbarButton(
            symbol: 'folder',
            tooltip: '文件管理',
            iconSize: 19,
            onPressed: onFiles,
          ),
          AppToolbarButton(
            symbol: 'ellipsis',
            tooltip: '会话菜单',
            iconSize: 20,
            onPressed: onMore,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _TakeoverPill extends StatelessWidget {
  const _TakeoverPill({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '接管会话以继续交互',
      child: Opacity(
        opacity: busy ? 0.45 : 1,
        child: SizedBox(
          height: 44,
          child: GestureDetector(
            key: const ValueKey<String>('session-takeover-pill'),
            behavior: HitTestBehavior.opaque,
            onTap: busy ? null : onPressed,
            child: Center(
              child: AppGlassSurface(
                borderRadius: BorderRadius.circular(999),
                fill: context.palette.composerFill,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const AppSymbol('hand.raised', size: 14),
                      const SizedBox(width: 6),
                      Text(
                        '接管会话以继续交互',
                        style: TextStyle(
                          color: context.palette.foreground,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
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

class _ChatErrorToast extends StatelessWidget {
  const _ChatErrorToast({
    required this.message,
    required this.onRetry,
    required this.onDismiss,
  });

  final String message;
  final Future<void> Function() onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: AppGlassSurface(
          borderRadius: BorderRadius.circular(20),
          fill: palette.elevatedFill,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
            child: Row(
              children: <Widget>[
                Icon(LucideIcons.circleAlert, size: 17, color: palette.danger),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, height: 1.3),
                  ),
                ),
                TextButton(onPressed: onRetry, child: const Text('重试')),
                SizedBox(
                  width: 36,
                  height: 36,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onDismiss,
                    child: const Center(child: AppSymbol('xmark', size: 16)),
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

class _SessionChatOpeningView extends StatelessWidget {
  const _SessionChatOpeningView({
    required this.error,
    required this.bottomInset,
    required this.onRetry,
  });

  final String? error;
  final double bottomInset;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    if (error != null) return _buildError(context, error!);
    return _OpeningSkeletonPulse(child: _buildSkeleton(context));
  }

  Widget _buildError(BuildContext context, String message) {
    final palette = context.palette;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppSymbol(
                'exclamationmark.triangle',
                size: 26,
                color: palette.secondaryText,
              ),
              const SizedBox(height: 14),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 15,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton(onPressed: onRetry, child: const Text('重试')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkeleton(BuildContext context) {
    final palette = context.palette;
    final fill = palette.foreground.withValues(
      alpha: context.isDark ? 0.13 : 0.075,
    );
    return Column(
      children: <Widget>[
        Expanded(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _SkeletonAssistantBlock(
                      widths: const <double>[0.78, 0.94, 0.56],
                      fill: fill,
                    ),
                    const SizedBox(height: 24),
                    Align(
                      alignment: Alignment.centerRight,
                      child: _SkeletonBubble(
                        width: 204,
                        height: 46,
                        fill: fill.withValues(alpha: 0.78),
                      ),
                    ),
                    const SizedBox(height: 24),
                    _SkeletonAssistantBlock(
                      widths: const <double>[0.88, 0.62],
                      fill: fill,
                    ),
                    const SizedBox(height: 24),
                    Align(
                      alignment: Alignment.centerRight,
                      child: _SkeletonBubble(
                        width: 148,
                        height: 42,
                        fill: fill.withValues(alpha: 0.78),
                      ),
                    ),
                    const SizedBox(height: 24),
                    _SkeletonAssistantBlock(
                      widths: const <double>[0.92, 0.72, 0.48],
                      fill: fill,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 10 + bottomInset),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  color: palette.composerFill,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: palette.stroke, width: 0.8),
                ),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: fill,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: 14,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: fill.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: fill.withValues(alpha: 0.9),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _OpeningSkeletonPulse extends StatefulWidget {
  const _OpeningSkeletonPulse({required this.child});

  final Widget child;

  @override
  State<_OpeningSkeletonPulse> createState() => _OpeningSkeletonPulseState();
}

class _OpeningSkeletonPulseState extends State<_OpeningSkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1050),
    );
    _opacity = Tween<double>(
      begin: 0.88,
      end: 0.48,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Opacity(opacity: 0.78, child: widget.child);
    }
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}

class _SkeletonAssistantBlock extends StatelessWidget {
  const _SkeletonAssistantBlock({required this.widths, required this.fill});

  final List<double> widths;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var index = 0; index < widths.length; index++) ...<Widget>[
          LayoutBuilder(
            builder: (context, constraints) {
              return Container(
                width: constraints.maxWidth * widths[index],
                height: 12,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(6),
                ),
              );
            },
          ),
          if (index != widths.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _SkeletonBubble extends StatelessWidget {
  const _SkeletonBubble({
    required this.width,
    required this.height,
    required this.fill,
  });

  final double width;
  final double height;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(22),
      ),
    );
  }
}

class _AssistantTypingIndicator extends StatefulWidget {
  const _AssistantTypingIndicator();

  @override
  State<_AssistantTypingIndicator> createState() =>
      _AssistantTypingIndicatorState();
}

class _AssistantTypingIndicatorState extends State<_AssistantTypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _revealTimer;
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    );
    _revealTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() => _revealed = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      opacity: _revealed ? 1 : 0,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final time = _controller.value * 1.25;
          return SizedBox(
            key: const ValueKey<String>('assistant-typing-indicator'),
            height: 28,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                for (var index = 0; index < 3; index++) ...<Widget>[
                  Transform.translate(
                    offset: Offset(
                      0,
                      -4 * (reduceMotion ? 0 : _bounce(time, index)),
                    ),
                    child: Opacity(
                      opacity: reduceMotion
                          ? 0.65
                          : 0.45 + 0.45 * _bounce(time, index),
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: palette.secondaryText,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                  if (index != 2) const SizedBox(width: 5.6),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  double _bounce(double time, int index) {
    var phase = ((time - index * 0.14) % 1.25) / 1.25;
    if (phase < 0) phase += 1;
    if (phase < 0 || phase > 0.42) return 0;
    return math.sin((phase / 0.42) * math.pi);
  }
}

class _AssistantTaskElapsedIndicator extends StatefulWidget {
  const _AssistantTaskElapsedIndicator({required this.startedAt});

  final DateTime startedAt;

  @override
  State<_AssistantTaskElapsedIndicator> createState() =>
      _AssistantTaskElapsedIndicatorState();
}

class _AssistantTaskElapsedIndicatorState
    extends State<_AssistantTaskElapsedIndicator> {
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _AssistantTaskElapsedIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startedAt != widget.startedAt) _syncTicker();
  }

  void _syncTicker() {
    _ticker?.cancel();
    _now = DateTime.now();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final elapsed = formatRuntimeElapsed(_now.difference(widget.startedAt));
    return SizedBox(
      key: const ValueKey<String>('assistant-task-elapsed'),
      height: 28,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          '用时 $elapsed',
          key: const ValueKey<String>('assistant-task-elapsed-text'),
          style: TextStyle(
            color: palette.tertiaryText,
            fontSize: 13,
            fontFeatures: const <ui.FontFeature>[
              ui.FontFeature.tabularFigures(),
            ],
          ),
        ),
      ),
    );
  }
}

class TimelineMessageRow extends StatelessWidget {
  const TimelineMessageRow({
    super.key,
    required this.entry,
    required this.api,
    required this.onRetry,
    this.onOpenImage,
    this.session,
    this.onOpenFile,
  });

  final TimelineEntry entry;
  final ApiClient api;
  final VoidCallback onRetry;
  final ValueChanged<TimelineAttachment>? onOpenImage;
  final SessionSummary? session;
  final ValueChanged<String>? onOpenFile;

  @override
  Widget build(BuildContext context) {
    final user = entry.isUser || entry.isLocal;
    if (user) return _buildUser(context);
    return _buildAssistant(context);
  }

  Widget _buildUser(BuildContext context) {
    final palette = context.palette;
    final attachments = entry.attachments;
    final text = entry.displayText;
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Padding(
        padding: const EdgeInsets.only(left: 48),
        child: Align(
          alignment: Alignment.centerRight,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (attachments.isNotEmpty) ...<Widget>[
                    _MessageAttachments(
                      attachments: attachments,
                      api: api,
                      alignment: WrapAlignment.end,
                      onOpenImage: onOpenImage,
                    ),
                    if (text.trim().isNotEmpty) const SizedBox(height: 8),
                  ],
                  if (text.trim().isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 17,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: palette.userBubble,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: SelectionArea(
                        child: Text(
                          text,
                          textAlign: TextAlign.left,
                          style: const TextStyle(
                            fontSize: 17,
                            height: 22 / 17,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Positioned(
                left: -30,
                bottom: 0,
                child: MessageDeliveryIndicator(entry: entry, onTap: onRetry),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAssistant(BuildContext context) {
    final palette = context.palette;
    final attachments = entry.attachments;
    final text = entry.displayText;
    final stopped =
        entry.status == 'interrupted' || entry.status == 'cancelled';
    final failed = entry.status == 'failed' || entry.status == 'error';
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (text.trim().isNotEmpty)
            SelectionArea(
              child: _AssistantMarkdown(
                text: text,
                api: api,
                session: session,
                onOpenFile: onOpenFile,
              ),
            ),
          if (attachments.isNotEmpty) ...<Widget>[
            if (text.trim().isNotEmpty) const SizedBox(height: 14),
            _MessageAttachments(
              attachments: attachments,
              api: api,
              alignment: WrapAlignment.start,
              onOpenImage: onOpenImage,
            ),
          ],
          if (stopped) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '已停止生成',
              style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
            ),
          ],
          if (failed) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '生成未完成',
              style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }
}

class MessageDeliveryIndicator extends StatelessWidget {
  const MessageDeliveryIndicator({
    super.key,
    required this.entry,
    required this.onTap,
  });

  final TimelineEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (!entry.isUser && !entry.isLocal) {
      return const SizedBox.shrink(
        key: ValueKey<String>('message-delivery-none'),
      );
    }
    final palette = context.palette;
    return switch (entry.effectiveDeliveryState) {
      DeliveryState.sending => const SizedBox(
        key: ValueKey<String>('message-delivery-sending'),
        width: 18,
        height: 44,
        child: Center(
          child: SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.6),
          ),
        ),
      ),
      DeliveryState.failed => GestureDetector(
        key: const ValueKey<String>('message-delivery-failed'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 24,
          height: 44,
          child: Center(
            child: Tooltip(
              message: '查看发送问题',
              child: Icon(
                LucideIcons.circleAlert,
                size: 16,
                color: palette.danger,
              ),
            ),
          ),
        ),
      ),
      DeliveryState.sent ||
      DeliveryState.accepted ||
      DeliveryState.uncertain ||
      null => const SizedBox.shrink(
        key: ValueKey<String>('message-delivery-sent'),
      ),
    };
  }
}

class _AssistantMarkdown extends StatelessWidget {
  const _AssistantMarkdown({
    required this.text,
    required this.api,
    this.compact = false,
    this.session,
    this.onOpenFile,
  });

  final String text;
  final ApiClient api;
  final bool compact;
  final SessionSummary? session;
  final ValueChanged<String>? onOpenFile;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final theme = Theme.of(context);
    final style = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: compact
          ? TextStyle(
              color: palette.secondaryText,
              fontSize: 12.5,
              height: 1.35,
            )
          : const TextStyle(fontSize: 17, height: 1.42),
      h1: compact
          ? TextStyle(
              color: palette.secondaryText,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              height: 1.25,
            )
          : const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
      h2: compact
          ? TextStyle(
              color: palette.secondaryText,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              height: 1.3,
            )
          : const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
      h3: compact
          ? TextStyle(
              color: palette.secondaryText,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              height: 1.35,
            )
          : const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
      blockSpacing: compact ? 6 : 10,
      listIndent: compact ? 16 : 22,
      code: TextStyle(
        fontFamily: 'Menlo',
        fontSize: compact ? 11.5 : 13.5,
        backgroundColor: palette.groupedFill,
        color: palette.foreground,
      ),
      codeblockDecoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(compact ? 10 : 14),
      ),
      codeblockPadding: EdgeInsets.all(compact ? 8 : 12),
      blockquoteDecoration: BoxDecoration(
        color: palette.groupedFill,
        border: Border(left: BorderSide(color: palette.stroke, width: 3)),
      ),
      blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.stroke)),
      ),
      a: TextStyle(
        color: palette.info,
        decoration: TextDecoration.underline,
        decorationColor: palette.info,
      ),
    );
    return MarkdownBody(
      data: linkifyWorkspaceInlineCode(text),
      styleSheet: style,
      onTapLink: (_, href, _) {
        if (href == null) return;
        final uri = Uri.tryParse(href);
        if (uri == null) return;
        final reference = WorkspaceFileReference.referenceFrom(uri);
        if (reference != null) {
          onOpenFile?.call(reference.pathWithLocation);
          return;
        }
        if (const <String>{
          'http',
          'https',
          'mailto',
        }.contains(uri.scheme.toLowerCase())) {
          unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
        }
      },
      imageBuilder: (uri, title, alt) {
        final reference = WorkspaceFileReference.referenceFrom(uri);
        final target = reference == null
            ? api.resolveServerUri(uri.toString())
            : uri;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: _MarkdownImage(
            api: api,
            uri: target,
            headers: reference == null
                ? api.authenticatedHeaders(target)
                : const <String, String>{},
            label: alt ?? title ?? '图片',
            reference: reference,
            session: session,
            onOpenFile: onOpenFile,
          ),
        );
      },
    );
  }
}

class _MarkdownImage extends StatefulWidget {
  const _MarkdownImage({
    required this.api,
    required this.uri,
    required this.headers,
    required this.label,
    required this.reference,
    required this.session,
    required this.onOpenFile,
  });

  final ApiClient api;
  final Uri uri;
  final Map<String, String> headers;
  final String label;
  final WorkspaceFileReference? reference;
  final SessionSummary? session;
  final ValueChanged<String>? onOpenFile;

  @override
  State<_MarkdownImage> createState() => _MarkdownImageState();
}

class _MarkdownImageState extends State<_MarkdownImage> {
  Uint8List? _bytes;
  bool _loading = false;
  bool _failed = false;
  bool _remoteFailed = false;
  int _attempt = 0;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadWorkspaceImage());
  }

  @override
  void didUpdateWidget(covariant _MarkdownImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri ||
        oldWidget.session?.id != widget.session?.id ||
        oldWidget.session?.connectorStatus != widget.session?.connectorStatus ||
        oldWidget.reference?.path != widget.reference?.path) {
      _bytes = null;
      _failed = false;
      _remoteFailed = false;
      unawaited(_loadWorkspaceImage());
    }
  }

  Future<void> _loadWorkspaceImage() async {
    final reference = widget.reference;
    if (reference == null) return;
    final generation = ++_generation;
    final session = widget.session;
    final root = session?.cwd;
    if (session == null ||
        root == null ||
        root.trim().isEmpty ||
        session.connectorStatus != RuntimePresence.online) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
          _bytes = null;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
      _bytes = null;
    });
    try {
      final downloaded = await widget.api.downloadWorkspaceFile(
        connectorId: session.connectorId,
        root: root,
        path: reference.path,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = false;
        _bytes = Uint8List.fromList(downloaded.bytes);
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
        _bytes = null;
      });
    }
  }

  void _retry() {
    setState(() {
      _attempt += 1;
      _failed = false;
      _loading = false;
      _remoteFailed = false;
    });
    unawaited(_loadWorkspaceImage());
  }

  Future<void> _showPreview() async {
    final bytes = _bytes;
    if (widget.reference != null && bytes == null) return;
    if (widget.reference == null && _remoteFailed) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭图片预览',
      barrierColor: Colors.black,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, _) {
        final palette = dialogContext.palette;
        final image = bytes != null
            ? Image.memory(bytes, fit: BoxFit.contain)
            : Image.network(
                widget.uri.toString(),
                headers: widget.headers,
                fit: BoxFit.contain,
              );
        return Material(
          color: palette.background,
          child: SafeArea(
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: 52,
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 52,
                        height: 52,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.of(dialogContext).pop(),
                          child: const Center(
                            child: AppSymbol('xmark', size: 19),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          widget.label.trim().isEmpty ? '查看图片' : widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 52),
                    ],
                  ),
                ),
                Expanded(
                  child: InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 6,
                    child: Center(child: image),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showWorkspaceMenu() async {
    final reference = widget.reference;
    final onOpenFile = widget.onOpenFile;
    if (reference == null || onOpenFile == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const AppSymbol('doc', size: 20),
            title: const Text('文件预览'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              onOpenFile(reference.pathWithLocation);
            },
          ),
        ),
      ),
    );
  }

  Widget _placeholder(BuildContext context, {required bool failed}) {
    final palette = context.palette;
    return Container(
      width: 320,
      height: 240,
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(16),
      ),
      alignment: Alignment.center,
      child: failed
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AppSymbol(
                  'arrow.clockwise',
                  size: 14,
                  color: palette.secondaryText,
                ),
                const SizedBox(width: 6),
                Text(
                  '轻点重试预览',
                  style: TextStyle(color: palette.secondaryText, fontSize: 13),
                ),
              ],
            )
          : const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 1.7),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = widget.reference != null;
    final failed = local ? _failed : _remoteFailed;
    final Widget image;
    if (local) {
      final bytes = _bytes;
      if (bytes != null) {
        image = ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => _placeholder(context, failed: true),
          ),
        );
      } else {
        image = _placeholder(context, failed: _failed && !_loading);
      }
    } else {
      image = ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.network(
          widget.uri.toString(),
          key: ValueKey<String>('${widget.uri}:$_attempt'),
          headers: widget.headers,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return _placeholder(context, failed: false);
          },
          errorBuilder: (_, _, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_remoteFailed) {
                setState(() => _remoteFailed = true);
              }
            });
            return _placeholder(context, failed: true);
          },
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420, maxHeight: 420),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: failed ? _retry : () => unawaited(_showPreview()),
          onLongPress: widget.reference == null
              ? null
              : () => unawaited(_showWorkspaceMenu()),
          child: image,
        ),
      ),
    );
  }
}

class _MessageAttachments extends StatelessWidget {
  const _MessageAttachments({
    required this.attachments,
    required this.api,
    required this.alignment,
    required this.onOpenImage,
  });

  final List<TimelineAttachment> attachments;
  final ApiClient api;
  final WrapAlignment alignment;
  final ValueChanged<TimelineAttachment>? onOpenImage;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: alignment == WrapAlignment.end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var index = 0; index < attachments.length; index++) ...<Widget>[
          if (attachments[index].isImage)
            _MessageImage(
              attachment: attachments[index],
              api: api,
              onOpen: onOpenImage,
            )
          else
            _MessageFileAttachment(attachment: attachments[index], api: api),
          if (index != attachments.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _MessageImage extends StatelessWidget {
  const _MessageImage({
    required this.attachment,
    required this.api,
    required this.onOpen,
  });

  final TimelineAttachment attachment;
  final ApiClient api;
  final ValueChanged<TimelineAttachment>? onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final local = attachment.localBytes;
    final raw = attachment.thumbnailUrl?.trim().isNotEmpty == true
        ? attachment.thumbnailUrl!
        : attachment.url;
    final target = raw == null || raw.trim().isEmpty
        ? null
        : api.resolveServerUri(raw);
    Widget image;
    if (local != null) {
      image = Image.memory(
        Uint8List.fromList(local),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _imageFallback(palette, '图片无法显示'),
      );
    } else if (target != null) {
      image = Image.network(
        target.toString(),
        headers: api.authenticatedHeaders(target),
        fit: BoxFit.contain,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return Container(
            width: 240,
            height: 180,
            decoration: BoxDecoration(
              color: palette.groupedFill.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 1.7),
            ),
          );
        },
        errorBuilder: (_, _, _) => _imageFallback(palette, '轻点重试预览'),
      );
    } else {
      image = _imageFallback(palette, '图片不可用');
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onOpen == null ? null : () => onOpen!(attachment),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280, maxHeight: 360),
        child: ClipRRect(borderRadius: BorderRadius.circular(16), child: image),
      ),
    );
  }

  Widget _imageFallback(AppPalette palette, String label) {
    return Container(
      width: 220,
      height: 120,
      color: palette.groupedFill.withValues(alpha: 0.6),
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(color: palette.secondaryText, fontSize: 13),
      ),
    );
  }
}

class _MessageFileAttachment extends StatelessWidget {
  const _MessageFileAttachment({required this.attachment, required this.api});

  final TimelineAttachment attachment;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final extension = attachment.name.contains('.')
        ? attachment.name.split('.').last.toUpperCase()
        : '';
    final description = <String>[
      extension.isEmpty ? '文件' : extension,
      if (attachment.size != null) _formatFileSize(attachment.size!),
    ].join(' · ');
    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.groupedFill.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(LucideIcons.fileText, size: 24, color: palette.secondaryText),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  attachment.name.isEmpty ? '附件' : attachment.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          AppSymbol('arrow.up.right', size: 14, color: palette.secondaryText),
        ],
      ),
    );
  }
}

String _formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(bytes < 10240 ? 1 : 0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _ImagePreviewOverlay extends StatelessWidget {
  const _ImagePreviewOverlay({required this.attachment, required this.api});

  final TimelineAttachment attachment;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    final local = attachment.localBytes;
    final raw = attachment.url ?? attachment.thumbnailUrl;
    final target = raw == null ? null : api.resolveServerUri(raw);
    final Widget image;
    if (local != null) {
      image = Image.memory(Uint8List.fromList(local), fit: BoxFit.contain);
    } else if (target != null) {
      image = Image.network(
        target.toString(),
        headers: api.authenticatedHeaders(target),
        fit: BoxFit.contain,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return const Center(child: CircularProgressIndicator());
        },
        errorBuilder: (_, _, _) =>
            const Icon(LucideIcons.imageOff, size: 42, color: Colors.white70),
      );
    } else {
      image = const Icon(LucideIcons.imageOff, size: 42, color: Colors.white70);
    }
    return Material(
      color: Colors.black,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(child: image),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      LucideIcons.x,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomMenuRow extends StatelessWidget {
  const _BottomMenuRow({
    required this.symbol,
    required this.title,
    required this.onTap,
  });

  final String symbol;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 50,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: <Widget>[
              AppSymbol(symbol, size: 19),
              const SizedBox(width: 13),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 16)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            value,
            style: TextStyle(
              fontFamily: monospace ? 'Menlo' : null,
              fontSize: monospace ? 13 : 15,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkspaceFilesSheet extends StatefulWidget {
  const _WorkspaceFilesSheet({
    required this.api,
    required this.connectorId,
    required this.root,
    required this.deviceName,
  });

  final ApiClient api;
  final String connectorId;
  final String root;
  final String deviceName;

  @override
  State<_WorkspaceFilesSheet> createState() => _WorkspaceFilesSheetState();
}

class _WorkspaceFilesSheetState extends State<_WorkspaceFilesSheet> {
  final List<String> _paths = <String>[];
  List<Map<String, dynamic>> _entries = const <Map<String, dynamic>>[];
  String? _currentPath;
  String? _error;
  bool _loading = true;
  bool _truncated = false;

  @override
  void initState() {
    super.initState();
    _paths.add(widget.root);
    unawaited(_load(widget.root));
  }

  Future<void> _load(String path) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.workspaceDirectory(
        connectorId: widget.connectorId,
        root: widget.root,
        path: path,
      );
      if (!mounted) return;
      final entries =
          asJsonList(result['entries'])
              .map(asJsonMap)
              .where((item) => stringValue(item['name'])?.isNotEmpty == true)
              .toList(growable: false)
            ..sort((left, right) {
              final leftDir = stringValue(left['type']) == 'directory';
              final rightDir = stringValue(right['type']) == 'directory';
              if (leftDir != rightDir) return leftDir ? -1 : 1;
              return (stringValue(left['name']) ?? '').compareTo(
                stringValue(right['name']) ?? '',
              );
            });
      setState(() {
        _loading = false;
        _currentPath = stringValue(result['path']) ?? path;
        _entries = entries;
        _truncated = boolValue(result['truncated']);
        _error = null;
      });
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法读取目录：$error';
      });
    }
  }

  void _openDirectory(String path) {
    _paths.add(path);
    unawaited(_load(path));
  }

  void _goBack() {
    if (_paths.length <= 1) {
      Navigator.of(context).pop();
      return;
    }
    _paths.removeLast();
    unawaited(_load(_paths.last));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 52,
                child: Tooltip(
                  message: _paths.length <= 1 ? '关闭' : '返回',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _goBack,
                    child: Center(
                      child: AppSymbol(
                        _paths.length <= 1 ? 'xmark' : 'chevron.left',
                        size: 19,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      widget.deviceName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      _currentPath ?? widget.root,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontFamily: 'Menlo',
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 52),
            ],
          ),
        ),
        Divider(height: 0.7, color: palette.stroke),
        Expanded(
          child: _loading
              ? const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  ),
                )
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: palette.secondaryText),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () => _load(_currentPath ?? widget.root),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : _entries.isEmpty
              ? Center(
                  child: Text(
                    '这个目录是空的',
                    style: TextStyle(color: palette.secondaryText),
                  ),
                )
              : ListView.separated(
                  itemCount: _entries.length + (_truncated ? 1 : 0),
                  separatorBuilder: (_, _) =>
                      Divider(height: 0.7, indent: 54, color: palette.stroke),
                  itemBuilder: (context, index) {
                    if (index == _entries.length) {
                      return Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          '目录内容过多，仅显示前 ${_entries.length} 项。',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 12.5,
                          ),
                        ),
                      );
                    }
                    final entry = _entries[index];
                    final name = stringValue(entry['name']) ?? '';
                    final path = stringValue(entry['path']) ?? name;
                    final type = stringValue(entry['type']) ?? 'file';
                    final size = entry['size'] is num
                        ? (entry['size'] as num).toInt()
                        : null;
                    final isDirectory = type == 'directory';
                    return InkWell(
                      onTap: isDirectory
                          ? () => _openDirectory(path)
                          : () => unawaited(_copyPath(path)),
                      child: SizedBox(
                        height: 54,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                isDirectory
                                    ? LucideIcons.folder
                                    : LucideIcons.file,
                                size: 20,
                                color: isDirectory
                                    ? palette.foreground
                                    : palette.secondaryText,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 15),
                                    ),
                                    if (!isDirectory &&
                                        size != null) ...<Widget>[
                                      const SizedBox(height: 2),
                                      Text(
                                        _formatFileSize(size),
                                        style: TextStyle(
                                          color: palette.secondaryText,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (isDirectory)
                                AppSymbol(
                                  'chevron.right',
                                  size: 13,
                                  color: palette.secondaryText,
                                )
                              else
                                AppSymbol(
                                  'doc.on.doc',
                                  size: 15,
                                  color: palette.secondaryText,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _copyPath(String path) async {
    await Clipboard.setData(ClipboardData(text: path));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('文件路径已复制'),
        duration: Duration(milliseconds: 900),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
