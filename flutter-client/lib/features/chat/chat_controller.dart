import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/network/api_client.dart';
import '../../core/session_extensions.dart';

enum _ConnectionPhase { inactive, connecting, reconnecting, connected }

class ChatController extends ChangeNotifier {
  ChatController({
    required this.api,
    required this.app,
    required this.sessionId,
    SessionSummary? initialSession,
  }) : _session = initialSession;

  final ApiClient api;
  final AppController app;
  final String sessionId;

  SessionSummary? _session;
  SessionStatus _status = SessionStatus.unknown;
  CapabilitySet _capabilities = const CapabilitySet.empty();
  final List<TimelineEntry> _items = <TimelineEntry>[];
  List<RuntimeCommand> _commands = const <RuntimeCommand>[];
  RuntimeSettingsCatalog? _catalogs;
  bool _openingReady = false;
  bool _syncing = false;
  bool _sending = false;
  bool _loadingOlder = false;
  bool _hasOlder = false;
  bool _switchingTakeover = false;
  bool _catalogsLoading = false;
  bool _working = false;
  bool _goalMode = false;
  String? _goalReplacementText;
  String? _queueBusyId;
  String? _catalogsError;
  String? _openingError;
  String? _error;
  final List<NoticeDraft> _noticeDrafts = <NoticeDraft>[];
  final List<PlanDocument> _planArchive = <PlanDocument>[];
  SessionQueueState? _queue;
  PlanningState? _planning;
  GoalState? _goalState;
  Map<String, dynamic> _runtimeMetadata = const <String, dynamic>{};
  int _runtimeUpdatedSeq = 0;
  bool _nativeHistoryBusy = false;
  String? _nativeHistoryError;
  _ConnectionPhase _connection = _ConnectionPhase.inactive;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  Timer? _goalPollTimer;
  Timer? _cacheWriteTimer;
  int _generation = 0;
  bool _disposed = false;
  int _lastSequence = 0;
  Map<String, dynamic> _lastSnapshotRaw = const <String, dynamic>{};
  List<RuntimeCommand> _cachedCommands = const <RuntimeCommand>[];

  SessionSummary? get session => _session;
  SessionStatus get status => _status;
  String get agentName {
    final session = _session;
    for (final candidate in <String?>[
      session?.runtimeName,
      session?.runtimeKind,
    ]) {
      final value = candidate?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return 'Agent';
  }

  List<TimelineEntry> get items => List<TimelineEntry>.unmodifiable(_items);
  List<RuntimeCommand> get commands {
    final session = _session;
    final offered = <RuntimeCommand>[];
    if (_capabilities.allows(
      'session.goal',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    )) {
      offered.add(
        const RuntimeCommand(
          id: 'goal',
          title: 'goal',
          description: '持续执行直到目标完成',
          enabled: true,
          acceptsArgs: true,
        ),
      );
    }
    if (_capabilities.allows(
      'session.planning',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    )) {
      offered.add(
        const RuntimeCommand(
          id: 'plan',
          title: 'plan',
          description: '进入原生规划：先出计划、确认后执行',
          enabled: true,
          acceptsArgs: true,
        ),
      );
    }
    offered.addAll(
      _commands.where(
        (command) => offered.every((item) => item.id != command.id),
      ),
    );
    return List<RuntimeCommand>.unmodifiable(offered);
  }

  RuntimeSettingsCatalog? get catalogs => _catalogs;
  bool get catalogsLoading => _catalogsLoading;
  String? get catalogsError => _catalogsError;
  bool get openingReady => _openingReady;
  bool get syncing => _syncing;
  bool get loading => !_openingReady;
  bool get loadingOlder => _loadingOlder;
  bool get hasOlder => _hasOlder;
  bool get sending => _sending;
  bool get working => _working;
  bool get switchingTakeover => _switchingTakeover;
  String? get openingError => _openingError;
  String? get error => _error;
  bool get socketConnected => _connection == _ConnectionPhase.connected;
  bool get connecting => _connection == _ConnectionPhase.connecting;
  bool get reconnecting => _connection == _ConnectionPhase.reconnecting;
  List<NoticeDraft> get noticeDrafts =>
      List<NoticeDraft>.unmodifiable(_noticeDrafts);
  List<NoticeDraft> get visibleNotices =>
      _noticeDrafts.where((draft) => draft.isVisible).toList(growable: false);
  List<NoticeDraft> get blockingNotices => _noticeDrafts
      .where((draft) => draft.isVisible && draft.blocksSession)
      .toList(growable: false);
  SessionQueueState? get queue => _queue;
  PlanningState? get planning => _planning;
  List<PlanDocument> get planDocuments {
    final seen = <String>{};
    return <PlanDocument>[...?_planning?.documents, ..._planArchive]
        .where((document) {
          final key = document.contentHash.isEmpty
              ? document.id
              : document.contentHash;
          return seen.add(key);
        })
        .toList(growable: false);
  }

  GoalState? get goalState => _goalState;
  String? get goalReplacementText => _goalReplacementText;
  bool get goalMode => _goalMode;
  bool get queueBusy => _queueBusyId != null;
  String? get queueBusyId => _queueBusyId;
  bool get nativeHistoryBusy => _nativeHistoryBusy;
  String? get nativeHistoryError => _nativeHistoryError;
  Map<String, dynamic> get runtimeMetadata => _runtimeMetadata;
  bool get nativeHistory => boolValue(_runtimeMetadata['nativeHistory']);

  bool get canCloseNativeTask {
    final session = _session;
    return _capabilities.allows(
      'session.close',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  bool get canContinueNativeHistory {
    final session = _session;
    final capability = _capabilities.find(
      'session.recover',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
    if (capability == null || !capability.supported || !capability.available) {
      return false;
    }
    return capability.allowed ||
        capability.unavailableReason == 'session_not_taken_over';
  }

  bool get connectorOnline =>
      _session?.connectorStatus == RuntimePresence.online;

  bool get goalUsable => canUseGoal && connectorOnline;
  bool get planningUsable => canUsePlanning && connectorOnline;

  bool get canUseGoal {
    final session = _session;
    return _capabilities.allows(
      'session.goal',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  bool get canUsePlanning {
    final session = _session;
    return _capabilities.allows(
      'session.planning',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  bool get canUsePlanningReview {
    final session = _session;
    return _capabilities.allows(
      'session.plan_review',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  bool get canUseInterrupt {
    final session = _session;
    return _capabilities.allows(
      'session.interrupt',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  bool get canUseSteer {
    final session = _session;
    return _capabilities.allows(
      'session.steer',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  bool get canManageQueue =>
      canQueueMessages && connectorOnline && (_session?.takeover ?? false);

  bool get queueMode =>
      canManageQueue && SessionQueueState.messageMustWait(_status, _queue);

  bool get canDeliverSend =>
      (_session?.takeover ?? false) && blockingNotices.isEmpty;

  bool canDeliver(MessageDelivery delivery) {
    return switch (delivery) {
      MessageDelivery.send => canDeliverSend,
      MessageDelivery.queue => queueMode,
      MessageDelivery.interrupt => queueMode && canUseInterrupt,
      MessageDelivery.steer =>
        canUseSteer && SessionQueueState.busyStatuses.contains(_status),
    };
  }

  PlanningState? get planReviewTarget {
    if (!canUsePlanningReview) return null;
    final state = _planning;
    if (state == null) return null;
    final review = state.review;
    final plan = state.proposal;
    final actions = state.capabilities?.actions ?? const <String>[];
    if (review == null ||
        plan == null ||
        !actions.any(
          const <String>{
            'approve_and_execute',
            'request_revision',
            'dismiss_review',
          }.contains,
        )) {
      return null;
    }
    final open = review.status == 'open';
    final retryable =
        review.status == 'approved' &&
        state.execution?.status == 'rejected' &&
        state.execution?.retryable == true;
    if (!open && !retryable) return null;
    if (review.planId != plan.planId ||
        review.planRevision != plan.revision ||
        review.contentHash != plan.contentHash) {
      return null;
    }
    return state;
  }

  bool get canChangeTakeover =>
      socketConnected &&
      _session?.takeover != null &&
      _session!.connectorStatus == RuntimePresence.online &&
      !_switchingTakeover;

  bool get canQueueMessages {
    final session = _session;
    return _capabilities.allows(
      'session.queue',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  bool get canInterrupt {
    final session = _session;
    return _capabilities.allows(
      'session.interrupt',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  bool get canAttach {
    final session = _session;
    return _capabilities.allows(
          'session.attachments',
          runtimeId: session?.runtimeId,
          runtimeType: session?.runtimeKind,
        ) ||
        _capabilities.allows(
          'session.attachment',
          runtimeId: session?.runtimeId,
          runtimeType: session?.runtimeKind,
        ) ||
        _capabilities.capabilities.isEmpty;
  }

  DateTime? get activeStartedAt {
    if (_status != SessionStatus.running) return null;
    return latestUserMessageStartedAt(_items);
  }

  bool get showsActiveTaskElapsed {
    return shouldShowActiveTaskElapsed(_status, _items);
  }

  bool get showsAssistantTypingIndicator {
    final session = _session;
    if (session == null || session.id.startsWith('local:')) return false;
    if (session.connectorStatus != RuntimePresence.online ||
        !socketConnected ||
        app.restoreConnectionError != null) {
      return false;
    }
    if (_status == SessionStatus.waitingApproval) return false;

    final hasOwnedDeliveryState = _items.any(
      (item) =>
          item.isLocal &&
          (item.deliveryState == DeliveryState.sending ||
              item.deliveryState == DeliveryState.failed),
    );
    if (hasOwnedDeliveryState) return false;

    final hasWaitingPending = _items.any(
      (item) =>
          item.isLocal &&
          (item.deliveryState == DeliveryState.accepted ||
              item.deliveryState == DeliveryState.uncertain),
    );
    final isAwaitingReply = switch (_status) {
      SessionStatus.running ||
      SessionStatus.pending ||
      SessionStatus.waiting => true,
      SessionStatus.idle ||
      SessionStatus.unknown => hasWaitingPending || _sending,
      _ => false,
    };
    if (!isAwaitingReply) return false;

    final lastUserIndex = _items.lastIndexWhere((item) => item.isUser);
    if (lastUserIndex < 0) return false;
    for (var index = lastUserIndex + 1; index < _items.length; index++) {
      final item = _items[index];
      if (item.isHidden || item.isTurnBoundary) continue;
      if (isAssistantResponseContent(item)) return false;
    }
    return true;
  }

  Future<void> load() async {
    _openingError = null;
    _syncing = false;
    _notify();

    final cached = await _restoreCachedSnapshot();
    if (_disposed) return;
    if (cached != null) {
      _applySnapshot(cached, replaceTimeline: true);
      _openingReady = true;
      _openingError = null;
      _syncing = true;
      _notify();
    }

    final connected = await _connectSocket(fromOpening: true);
    if (_disposed) return;
    if (!connected) {
      _connection = _ConnectionPhase.reconnecting;
      _syncing = false;
      _notify();
      _scheduleReconnect(_generation);
      return;
    }

    _syncing = true;
    _notify();
    try {
      final snapshot = await api.sessionSnapshot(
        sessionId,
        limit: 100,
        turnLimit: 5,
      );
      if (_disposed) return;
      _applySnapshot(snapshot, replaceTimeline: true);
      unawaited(_cacheSnapshot(snapshot));
      _openingReady = true;
      _openingError = null;
      unawaited(_markRead());
      _startExtensionSync();
    } on AppException catch (error) {
      if (!_openingReady) _openingError = error.message;
    } catch (error) {
      if (!_openingReady) _openingError = '加载会话失败：$error';
    } finally {
      _syncing = false;
      _notify();
    }
  }

  Future<void> refresh() async {
    _error = null;
    try {
      final snapshot = await api.sessionSnapshot(
        sessionId,
        limit: 100,
        turnLimit: 5,
      );
      if (_disposed) return;
      _applySnapshot(snapshot, replaceTimeline: !_openingReady);
      unawaited(_cacheSnapshot(snapshot));
      _openingReady = true;
      _openingError = null;
      unawaited(_markRead());
      _startExtensionSync();
      _notify();
    } on AppException catch (error) {
      _error = error.message;
      _notify();
    }
  }

  Future<SessionSnapshot?> _restoreCachedSnapshot() async {
    try {
      final archive = await app.readCachedSession(sessionId);
      if (archive == null) return null;
      final raw = asJsonMap(archive['raw']);
      final sessionJson = asJsonMap(raw['session']);
      if (sessionJson.isEmpty) return null;
      final timeline = asJsonMap(raw['timeline']);
      final items =
          asJsonList(timeline['items'])
              .map(asJsonMap)
              .map(TimelineEntry.fromJson)
              .where((item) => item.id.isNotEmpty)
              .toList()
            ..sort((left, right) {
              final byOrder = left.orderSeq.compareTo(right.orderSeq);
              return byOrder == 0 ? left.id.compareTo(right.id) : byOrder;
            });
      final commands = asJsonList(archive['commands'])
          .map(asJsonMap)
          .map(RuntimeCommand.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false);
      final session = SessionSummary.fromJson(sessionJson);
      final state = asJsonMap(raw['state']);
      _lastSnapshotRaw = Map<String, dynamic>.from(raw);
      _cachedCommands = commands;
      return SessionSnapshot(
        session: session,
        status: SessionStatus.parse(state['status'] ?? session.status.name),
        items: items,
        commands: commands,
        capabilities: CapabilitySet.fromJson(
          asJsonMap(raw['effectiveCapabilities']),
        ),
        hasOlder: boolValue(timeline['hasMore']),
        nextSeq: intValue(timeline['nextSeq']),
        raw: raw,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _cacheSnapshot(SessionSnapshot snapshot) {
    _lastSnapshotRaw = Map<String, dynamic>.from(snapshot.raw);
    _cachedCommands = snapshot.commands;
    return _writeCurrentCache();
  }

  Future<void> _writeCurrentCache() {
    final session = _session;
    if (session == null || _lastSnapshotRaw.isEmpty) {
      return Future<void>.value();
    }
    final raw = Map<String, dynamic>.from(_lastSnapshotRaw);
    raw['session'] = session.toJson();
    raw['state'] = <String, dynamic>{
      ...asJsonMap(_lastSnapshotRaw['state']),
      'status': _status.name,
      'updatedSeq': _runtimeUpdatedSeq,
      'metadata': _runtimeMetadata,
    };
    final timeline = Map<String, dynamic>.from(
      asJsonMap(_lastSnapshotRaw['timeline']),
    );
    timeline['items'] = _items
        .where((item) => !item.isLocal && item.raw.isNotEmpty)
        .map((item) => item.raw)
        .toList(growable: false);
    timeline['hasMore'] = _hasOlder;
    if (_lastSequence > 0) timeline['nextSeq'] = _lastSequence;
    raw['timeline'] = timeline;
    return app.cacheSession(sessionId, <String, dynamic>{
      'version': 1,
      'raw': raw,
      'commands': _cachedCommands.map((item) => item.toJson()).toList(),
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> _markRead() async {
    try {
      await api.markSessionRead(sessionId);
    } catch (_) {
      // Read receipts are advisory and must not interrupt an open session.
    }
  }

  Future<void> loadOlder() async {
    if (_loadingOlder || !_hasOlder || _items.isEmpty) return;
    final serverItems = _items.where((item) => !item.isLocal).toList();
    if (serverItems.isEmpty) return;
    final before = serverItems.first.orderSeq;
    if (before <= 0) return;
    _loadingOlder = true;
    _notify();
    try {
      final page = await api.timelineHistory(sessionId, beforeOrderSeq: before);
      if (_disposed) return;
      final existing = _items.map((item) => item.id).toSet();
      _items.addAll(page.items.where((item) => existing.add(item.id)));
      _sortItems();
      _hasOlder = page.hasMore;
      _notify();
    } on AppException catch (error) {
      _error = error.message;
      _notify();
    } finally {
      _loadingOlder = false;
      _notify();
    }
  }

  Future<void> loadCatalogs() async {
    if (_catalogsLoading) return;
    _catalogsLoading = true;
    _catalogsError = null;
    _notify();
    try {
      _catalogs = await api.runtimeCatalogs(sessionId);
      _catalogsError = null;
    } on AppException catch (error) {
      _catalogsError = error.message;
    } catch (_) {
      _catalogsError = '无法读取当前会话的模型和权限设置';
    } finally {
      _catalogsLoading = false;
      _notify();
    }
  }

  void _applySnapshot(
    SessionSnapshot snapshot, {
    required bool replaceTimeline,
  }) {
    _session = snapshot.session;
    _status = snapshot.status;
    _capabilities = snapshot.capabilities;
    _commands = snapshot.commands;
    _hasOlder = snapshot.hasOlder;
    final state = asJsonMap(snapshot.raw['state']);
    if (state.isNotEmpty) {
      _runtimeUpdatedSeq = intValue(state['updatedSeq']);
      _runtimeMetadata = asJsonMap(state['metadata']);
    }
    if (snapshot.raw['notices'] is List) {
      _replaceNotices(
        asJsonList(snapshot.raw['notices'])
            .map(asJsonMap)
            .map(RuntimeNotice.fromJson)
            .where((notice) => notice.noticeId.isNotEmpty)
            .toList(growable: false),
      );
    }
    final rawQueue = nullableJsonMap(snapshot.raw['queue']);
    if (rawQueue != null) {
      _applyQueue(SessionQueueState.fromJson(rawQueue));
    }
    final rawGoal = nullableJsonMap(snapshot.raw['goalState']);
    if (rawGoal != null) {
      _applyGoal(GoalState.fromJson(rawGoal));
    }
    app.upsertSession(snapshot.session);
    if (replaceTimeline) {
      final locals = _items
          .where((item) => item.isLocal)
          .toList(growable: false);
      _items
        ..clear()
        ..addAll(
          reconcileTimelineSnapshot(
            serverItems: snapshot.items,
            localItems: locals,
          ),
        );
    } else {
      for (final item in snapshot.items) {
        _mergeTimelineItem(item);
      }
    }
    _sortItems();
  }

  void _startExtensionSync() {
    unawaited(refreshPlanning());
    unawaited(refreshGoal());
    if (_queue == null && canQueueMessages) {
      unawaited(refreshQueue());
    }
    _goalPollTimer ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (!_disposed && socketConnected && goalUsable) {
        unawaited(refreshGoal());
      }
    });
  }

  void _replaceNotices(List<RuntimeNotice> values) {
    final existing = <String, NoticeDraft>{
      for (final draft in _noticeDrafts) draft.id: draft,
    };
    final updated = <NoticeDraft>[];
    for (final value in values) {
      if (value.sessionId.isNotEmpty && value.sessionId != sessionId) {
        continue;
      }
      final draft = existing[value.id] ?? NoticeDraft(value);
      if (existing.containsKey(value.id)) draft.update(value);
      updated.add(draft);
    }
    _noticeDrafts
      ..clear()
      ..addAll(updated);
  }

  void _mergeNotice(RuntimeNotice notice) {
    if (notice.sessionId.isNotEmpty && notice.sessionId != sessionId) return;
    final index = _noticeDrafts.indexWhere((draft) => draft.id == notice.id);
    if (index < 0) {
      _noticeDrafts.add(NoticeDraft(notice));
    } else {
      _noticeDrafts[index].update(notice);
    }
  }

  void _applyQueue(SessionQueueState? next) {
    if (next == null) return;
    if (next.sessionId.isNotEmpty && next.sessionId != sessionId) return;
    _queue = SessionQueueState.merge(_queue, next);
  }

  void _applyGoal(GoalState state) {
    if (state.sessionId.isNotEmpty && state.sessionId != sessionId) return;
    final current = _goalState;
    if (current != null && (current.revision ?? 0) > (state.revision ?? 0)) {
      return;
    }
    _goalState = state;
  }

  void _applyPlanning(PlanningState state) {
    if (state.sessionId.isNotEmpty && state.sessionId != sessionId) return;
    _planning = _planning?.merge(state) ?? state;
  }

  Future<bool> _connectSocket({bool fromOpening = false}) async {
    if (_disposed) return false;
    final generation = ++_generation;
    _reconnectTimer?.cancel();
    await _subscription?.cancel();
    await _channel?.sink.close();
    _subscription = null;
    _channel = null;
    _connection = fromOpening
        ? _ConnectionPhase.connecting
        : _ConnectionPhase.reconnecting;
    _notify();
    try {
      final channel = await api.openSessionSocket(sessionId);
      if (_disposed || generation != _generation) {
        await channel.sink.close();
        return false;
      }
      _channel = channel;
      _connection = _ConnectionPhase.connected;
      _notify();
      _subscription = channel.stream.listen(
        _handleSocketFrame,
        onError: (Object _) => _scheduleReconnect(generation),
        onDone: () => _scheduleReconnect(generation),
        cancelOnError: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _scheduleReconnect(int generation) {
    if (_disposed || generation != _generation) return;
    _connection = _ConnectionPhase.reconnecting;
    _notify();
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 2), () async {
      if (_disposed || generation != _generation) return;
      // Always restore the live channel first. A snapshot is authoritative
      // synchronization and must not run before the transport is connected.
      final connected = await _connectSocket(fromOpening: false);
      if (_disposed) return;
      if (!connected) {
        _scheduleReconnect(_generation);
        return;
      }
      await refresh();
    });
  }

  void _handleSocketFrame(dynamic raw) {
    try {
      final value = raw is String ? jsonDecode(raw) : raw;
      final json = asJsonMap(value);
      final type = stringValue(json['type']) ?? '';
      if (type == 'keepalive' || json.isEmpty) return;
      final event = SessionSocketEvent.fromJson(json);
      if (event.sequence > 0 && event.sequence < _lastSequence) return;
      if (event.sequence > _lastSequence) _lastSequence = event.sequence;
      switch (event.type) {
        case 'timeline.item_created':
        case 'timeline.item_updated':
          final item = TimelineEntry.fromJson(asJsonMap(event.payload['item']));
          if (item.id.isNotEmpty) _mergeTimelineItem(item);
        case 'timeline.snapshot':
          final incoming = asJsonList(event.payload['items'])
              .map(asJsonMap)
              .map(TimelineEntry.fromJson)
              .where((item) => item.id.isNotEmpty)
              .toList();
          final locals = _items.where((item) => item.isLocal).toList();
          _items
            ..clear()
            ..addAll(
              reconcileTimelineSnapshot(
                serverItems: incoming,
                localItems: locals,
              ),
            );
        case 'runtime.state.updated':
          final state = asJsonMap(event.payload['state']);
          final updatedSeq = intValue(state['updatedSeq']);
          if (updatedSeq >= _runtimeUpdatedSeq) {
            _runtimeUpdatedSeq = updatedSeq;
            _status = SessionStatus.parse(state['status']);
            _runtimeMetadata = asJsonMap(state['metadata']);
          }
        case 'runtime.capability.updated':
          final incoming = CapabilitySet.fromJson(
            asJsonMap(event.payload['capabilitySet'] ?? event.payload),
          );
          if (incoming.revision >= _capabilities.revision) {
            _capabilities = incoming;
          }
        case 'runtime.queue.updated':
          final queueJson = nullableJsonMap(event.payload['queue']);
          if (queueJson != null) {
            _applyQueue(SessionQueueState.fromJson(queueJson));
          }
        case 'runtime.notice.snapshot':
          _replaceNotices(
            asJsonList(event.payload['notices'])
                .map(asJsonMap)
                .map(RuntimeNotice.fromJson)
                .where((notice) => notice.noticeId.isNotEmpty)
                .toList(growable: false),
          );
        case 'runtime.notice.updated':
          final noticeJson = nullableJsonMap(event.payload['notice']);
          if (noticeJson != null) {
            _mergeNotice(RuntimeNotice.fromJson(noticeJson));
          }
        case 'goal.state.updated':
          final stateJson = nullableJsonMap(
            event.payload['state'] ?? event.payload,
          );
          if (stateJson != null) {
            _applyGoal(GoalState.fromJson(stateJson));
          }
        case 'planning.state.updated':
          final stateJson = nullableJsonMap(
            event.payload['state'] ?? event.payload,
          );
          if (stateJson != null) {
            _applyPlanning(PlanningState.fromJson(stateJson));
          }
        case 'session.meta.updated':
          final session = SessionSummary.fromJson(
            asJsonMap(event.payload['session']),
          );
          if (session.id == sessionId) {
            _session = session;
            app.upsertSession(session);
          }
        case 'session.refetch_required':
          unawaited(refresh());
        default:
          break;
      }
      _sortItems();
      _notify();
    } catch (_) {
      // Unknown or partially compatible frames are ignored. The next event or
      // reconnect recovery reconciles the authoritative snapshot.
    }
  }

  void _mergeTimelineItem(TimelineEntry incoming) {
    if (incoming.sessionId.isNotEmpty && incoming.sessionId != sessionId) {
      return;
    }
    final clientId = incoming.echoClientMessageId;
    if (clientId != null) {
      _items.removeWhere(
        (item) => item.isLocal && item.clientMessageId == clientId,
      );
    }
    final index = _items.indexWhere((item) => item.id == incoming.id);
    if (index < 0) {
      _items.add(incoming);
      return;
    }
    final current = _items[index];
    if (incoming.revision > current.revision ||
        (incoming.revision == current.revision &&
            incoming.updatedSeq >= current.updatedSeq)) {
      _items[index] = incoming;
    }
  }

  void _sortItems() {
    _items.sort((left, right) {
      final byOrder = left.orderSeq.compareTo(right.orderSeq);
      return byOrder == 0 ? left.id.compareTo(right.id) : byOrder;
    });
  }

  Future<bool> send(
    String text, {
    RuntimeCommand? command,
    List<ComposerAttachmentDraft> attachments =
        const <ComposerAttachmentDraft>[],
    MessageDelivery? delivery,
  }) async {
    final content = text.trim();
    if ((content.isEmpty && command == null && attachments.isEmpty) ||
        _sending) {
      return false;
    }

    if (command?.id == 'goal') {
      if (content.isEmpty && attachments.isEmpty) {
        _goalMode = true;
        _notify();
        return true;
      }
      return _sendGoal(content, attachments);
    }
    if (command?.id == 'plan') {
      final parsed = PlanningCommand.parse(
        content.isEmpty ? '/plan' : '/plan $content',
      );
      return _sendPlanning(
        parsed?.command ?? 'enter_plan',
        content: parsed?.content,
        attachments: attachments,
      );
    }
    if (command == null) {
      final planning = PlanningCommand.parse(text);
      if (planning != null) {
        return _sendPlanningCommand(planning, attachments);
      }
      if (goalUsable) {
        final trimmed = text.trim();
        if (trimmed == '/goal') {
          _goalMode = true;
          _notify();
          return true;
        }
        if (trimmed.startsWith('/goal ')) {
          return _sendGoal(trimmed.substring(6), attachments);
        }
        if (_goalMode) return _sendGoal(trimmed, attachments);
      }
    }
    if (command != null && attachments.isNotEmpty) {
      _error = '运行指令前请移除附件；草稿会保留。';
      _notify();
      return false;
    }
    final chosenDelivery =
        delivery ?? (queueMode ? MessageDelivery.queue : MessageDelivery.send);
    if (command == null && !canDeliver(chosenDelivery)) {
      _error = '当前任务仍在执行，此智能体不支持排队消息';
      _notify();
      return false;
    }
    final clientMessageId = newClientMessageId();
    final localAttachments = attachments
        .map(
          (file) => TimelineAttachment(
            name: file.name,
            mediaType: file.mediaType,
            url: null,
            fileId: null,
            localBytes: file.bytes,
            size: file.bytes.length,
          ),
        )
        .toList(growable: false);
    final pending = TimelineEntry.localUserMessage(
      sessionId: sessionId,
      clientMessageId: clientMessageId,
      text: command == null ? content : '/${command.id} $content'.trim(),
      attachments: localAttachments,
    );
    _items.add(pending);
    _sending = true;
    _error = null;
    _sortItems();
    _notify();

    try {
      var attachmentIds = const <String>[];
      if (attachments.isNotEmpty) {
        final uploaded = await _uploadAttachments(attachments);
        final remoteAttachments = uploaded
            .map(
              (item) => TimelineAttachment.fromJson(item, sessionId: sessionId),
            )
            .toList(growable: false);
        attachmentIds = remoteAttachments
            .map((item) => item.fileId)
            .whereType<String>()
            .where((id) => id.isNotEmpty)
            .toList(growable: false);
        _replacePending(
          clientMessageId,
          pending.withContentAttachments(remoteAttachments),
        );
      }
      final queueCapability = _capabilities.find(
        'session.queue',
        runtimeId: _session?.runtimeId,
        runtimeType: _session?.runtimeKind,
      );
      final persistBeforeDispatch =
          chosenDelivery == MessageDelivery.send &&
          !content.trimLeft().startsWith('/') &&
          queueCapability?.usable == true &&
          queueCapability?.metadata['persistBeforeDispatch'] == true;
      final result = command == null
          ? chosenDelivery == MessageDelivery.steer
                ? await api.steerMessage(
                    sessionId: sessionId,
                    content: content,
                    clientMessageId: clientMessageId,
                    attachmentIds: attachmentIds,
                  )
                : await api.sendMessage(
                    sessionId: sessionId,
                    content: content,
                    clientMessageId: clientMessageId,
                    queue: persistBeforeDispatch ? 'auto' : chosenDelivery.queueField,
                    attachmentIds: attachmentIds,
                  )
          : await api.executeCommand(
              sessionId: sessionId,
              commandId: command.id,
              raw: '/${command.id}${content.isEmpty ? '' : ' $content'}',
            );
      final accepted = boolValue(result['ok'], true);
      if (!accepted) {
        final error = asJsonMap(result['error']);
        throw AppException(stringValue(error['message']) ?? '运行时没有接受这条消息');
      }
      final resultPayload = asJsonMap(result['result']);
      final queued =
          command == null && stringValue(resultPayload['delivery']) == 'queued';
      if (queued) {
        final queueJson = nullableJsonMap(resultPayload['queue']);
        if (queueJson != null) {
          _applyQueue(SessionQueueState.fromJson(queueJson));
        }
        _items.removeWhere(
          (item) => item.isLocal && item.clientMessageId == clientMessageId,
        );
        _sending = false;
        _notify();
        return true;
      }
      _replacePending(
        clientMessageId,
        pending.copyWith(deliveryState: DeliveryState.accepted),
      );
      _sending = false;
      _notify();
      return true;
    } catch (error) {
      _replacePending(
        clientMessageId,
        pending.copyWith(
          deliveryState: DeliveryState.failed,
          localFailure: error is AppException ? error.message : '$error',
        ),
      );
      _sending = false;
      _notify();
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> _uploadAttachments(
    List<ComposerAttachmentDraft> attachments,
  ) {
    return api.uploadAttachments(
      sessionId,
      attachments
          .map(
            (file) =>
                (name: file.name, mediaType: file.mediaType, bytes: file.bytes),
          )
          .toList(growable: false),
    );
  }

  Future<bool> _sendPlanningCommand(
    PlanningCommand planning,
    List<ComposerAttachmentDraft> attachments,
  ) {
    return _sendPlanning(
      planning.command,
      content: planning.content,
      attachments: attachments,
    );
  }

  Future<bool> _sendPlanning(
    String command, {
    String? content,
    String? feedback,
    String? reviewId,
    String? planId,
    int? planRevision,
    String? contentHash,
    String? epoch,
    List<ComposerAttachmentDraft> attachments =
        const <ComposerAttachmentDraft>[],
  }) async {
    if (_working) return false;
    if (command != 'submit_task' && attachments.isNotEmpty) {
      _error = '这个规划命令不接受附件';
      _notify();
      return false;
    }
    _working = true;
    _error = null;
    _notify();
    try {
      final uploaded = attachments.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _uploadAttachments(attachments);
      final attachmentIds = uploaded
          .map((item) => stringValue(item['fileId']))
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toList(growable: false);
      final response = await api.executePlanning(
        sessionId: sessionId,
        command: command,
        content: content,
        feedback: feedback,
        reviewId: reviewId,
        planId: planId,
        planRevision: planRevision,
        contentHash: contentHash,
        epoch: epoch,
        attachmentIds: attachmentIds,
      );
      if (response.state != null) _applyPlanning(response.state!);
      await refreshPlanning();
      if (!response.ok) {
        throw AppException(
          response.message ??
              (response.outcome == 'rejected'
                  ? '规划操作未完成。'
                  : '规划操作结果尚未确认，请刷新状态。'),
        );
      }
      return true;
    } on AppException catch (error) {
      _error = error.message;
      return false;
    } catch (error) {
      _error = '规划操作失败：$error';
      return false;
    } finally {
      _working = false;
      _notify();
    }
  }

  Future<bool> _sendGoal(
    String objectiveText,
    List<ComposerAttachmentDraft> attachments, {
    bool confirmed = false,
  }) async {
    final objective = objectiveText.trim();
    if (objective.isEmpty || _working) return false;
    if (!confirmed && _goalState?.goal != null) {
      _goalReplacementText = objective;
      _pendingGoalReplacementAttachments = attachments;
      _notify();
      return false;
    }
    final state = _goalState;
    if (!goalUsable ||
        state == null ||
        state.freshness != 'fresh' ||
        !(state.capabilities?.actions.contains('set') ?? false)) {
      _error = '当前会话暂时无法设置目标';
      _notify();
      return false;
    }
    _working = true;
    _error = null;
    _notify();
    try {
      final uploaded = attachments.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _uploadAttachments(attachments);
      final attachmentIds = uploaded
          .map((item) => stringValue(item['fileId']))
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toList(growable: false);
      final ok = await _executeGoal(
        action: 'set',
        expectedRevision: state.revision ?? 0,
        objective: objective,
        attachmentIds: attachmentIds,
      );
      if (ok) {
        _goalMode = false;
        _goalReplacementText = null;
        _pendingGoalReplacementAttachments = const <ComposerAttachmentDraft>[];
      }
      return ok;
    } finally {
      _working = false;
      _notify();
    }
  }

  List<ComposerAttachmentDraft> _pendingGoalReplacementAttachments =
      const <ComposerAttachmentDraft>[];

  Future<bool> confirmGoalReplacement() async {
    final text = _goalReplacementText;
    if (text == null) return false;
    final attachments = _pendingGoalReplacementAttachments;
    _goalReplacementText = null;
    _pendingGoalReplacementAttachments = const <ComposerAttachmentDraft>[];
    _notify();
    return _sendGoal(text, attachments, confirmed: true);
  }

  void cancelGoalReplacement() {
    if (_goalReplacementText == null) return;
    _goalReplacementText = null;
    _pendingGoalReplacementAttachments = const <ComposerAttachmentDraft>[];
    _notify();
  }

  void enterGoalMode() {
    if (!goalUsable || _goalMode) return;
    _goalMode = true;
    _notify();
  }

  void cancelGoalMode() {
    if (!_goalMode) return;
    _goalMode = false;
    _notify();
  }

  void _replacePending(String clientMessageId, TimelineEntry replacement) {
    final index = _items.indexWhere(
      (item) => item.isLocal && item.clientMessageId == clientMessageId,
    );
    if (index >= 0) _items[index] = replacement;
  }

  Future<void> retry(TimelineEntry entry) async {
    if (entry.deliveryState != DeliveryState.failed || _sending) return;
    if (_status.isBusy && !canQueueMessages) {
      _error = '当前任务仍在执行，此智能体不支持排队消息';
      _notify();
      return;
    }
    final index = _items.indexWhere((item) => item.id == entry.id);
    if (index < 0) return;
    _items[index] = entry.copyWith(
      deliveryState: DeliveryState.sending,
      localFailure: '',
    );
    _sending = true;
    _notify();
    try {
      final result = await api.sendMessage(
        sessionId: sessionId,
        content: entry.displayText,
        clientMessageId: entry.clientMessageId!,
        queue: queueMode ? MessageDelivery.queue.queueField : null,
      );
      if (!boolValue(result['ok'], true)) {
        throw const AppException('运行时没有接受这条消息');
      }
      final payload = asJsonMap(result['result']);
      if (stringValue(payload['delivery']) == 'queued') {
        final queueJson = nullableJsonMap(payload['queue']);
        if (queueJson != null) {
          _applyQueue(SessionQueueState.fromJson(queueJson));
        }
        _items.removeWhere((item) => item.id == entry.id);
        return;
      }
      _replacePending(
        entry.clientMessageId!,
        entry.copyWith(deliveryState: DeliveryState.accepted),
      );
    } catch (error) {
      _replacePending(
        entry.clientMessageId!,
        entry.copyWith(
          deliveryState: DeliveryState.failed,
          localFailure: error is AppException ? error.message : '$error',
        ),
      );
    } finally {
      _sending = false;
      _notify();
    }
  }

  void dismissLocal(TimelineEntry entry) {
    if (!entry.isLocal || _sending) return;
    final before = _items.length;
    _items.removeWhere((item) => item.id == entry.id && item.isLocal);
    if (_items.length != before) _notify();
  }

  Future<void> refreshPlanning() async {
    if (_disposed || (!canUsePlanning && _planning == null)) return;
    try {
      final state = await api.planningState(sessionId);
      if (_disposed) return;
      _applyPlanning(state);
      try {
        final documents = await api.planDocuments(sessionId);
        if (!_disposed) {
          _planArchive
            ..clear()
            ..addAll(documents);
        }
      } catch (_) {
        // The live state is authoritative; archive access is advisory.
      }
      _notify();
    } catch (_) {
      // Planning is refreshed silently; the header/connection state carries
      // the user-facing failure and retry path.
    }
  }

  Future<void> refreshGoal() async {
    if (_disposed || (!goalUsable && _goalState == null)) return;
    try {
      var state = await api.goalState(sessionId);
      if (_disposed) return;
      final pendingId = state.pendingOperationId;
      if (pendingId != null && pendingId.isNotEmpty) {
        try {
          await api.goalOperation(sessionId: sessionId, operationId: pendingId);
          state = await api.goalState(sessionId);
        } catch (_) {
          // Keep the observed pending state; the next poll reconciles it.
        }
      }
      if (_disposed) return;
      _applyGoal(state);
      _notify();
    } catch (_) {
      // Background polling never replaces the visible timeline with an error.
    }
  }

  Future<void> refreshQueue() async {
    if (_disposed || !canQueueMessages) return;
    try {
      final next = await api.runtimeQueue(sessionId);
      if (_disposed) return;
      _applyQueue(next);
      _notify();
    } catch (_) {
      // The current queue projection remains readable until an event arrives.
    }
  }

  Future<bool> _runQueueAction(
    String busyId,
    Future<SessionQueueState> Function() operation,
  ) async {
    if (_queueBusyId != null || !canManageQueue) return false;
    _queueBusyId = busyId;
    _error = null;
    _notify();
    try {
      final next = await operation();
      if (_disposed) return false;
      _applyQueue(next);
      return true;
    } on AppException catch (error) {
      _error = error.message;
      unawaited(refreshQueue());
      return false;
    } catch (error) {
      _error = '队列操作失败：$error';
      unawaited(refreshQueue());
      return false;
    } finally {
      _queueBusyId = null;
      _notify();
    }
  }

  Future<bool> editQueueItem(String messageId, String content) {
    return _runQueueAction(
      messageId,
      () => api.updateQueueItem(
        sessionId: sessionId,
        messageId: messageId,
        content: content.trim(),
      ),
    );
  }

  Future<bool> deleteQueueItem(String messageId) {
    return _runQueueAction(
      messageId,
      () => api.deleteQueueItem(sessionId: sessionId, messageId: messageId),
    );
  }

  Future<bool> retryQueueItem(String messageId) {
    return _runQueueAction(
      messageId,
      () => api.retryQueueItem(sessionId: sessionId, messageId: messageId),
    );
  }

  Future<bool> sendQueueItemNow(String messageId) {
    return _runQueueAction(
      messageId,
      () => api.sendQueueItemNow(sessionId: sessionId, messageId: messageId),
    );
  }

  Future<bool> resumeQueue() {
    return _runQueueAction('*', () => api.resumeQueue(sessionId));
  }

  Future<bool> clearQueue() {
    return _runQueueAction('*', () => api.clearQueue(sessionId));
  }

  NoticeDraft? _noticeById(String noticeId) {
    for (final draft in _noticeDrafts) {
      if (draft.id == noticeId) return draft;
    }
    return null;
  }

  void selectNoticeOption(
    String noticeId,
    NoticeInputQuestion question,
    String optionId,
  ) {
    final draft = _noticeById(noticeId);
    if (draft == null) return;
    draft.select(optionId, question);
    _notify();
  }

  void setNoticeCustom(
    String noticeId,
    NoticeInputQuestion question,
    String text,
  ) {
    final draft = _noticeById(noticeId);
    if (draft == null) return;
    draft.setCustom(text, question);
    _notify();
  }

  void setNoticeCustomSelected(
    String noticeId,
    NoticeInputQuestion question,
    bool selected,
  ) {
    final draft = _noticeById(noticeId);
    if (draft == null) return;
    draft.setCustomSelected(selected, question);
    _notify();
  }

  void setNoticeField(
    String noticeId,
    String actionId,
    String fieldId,
    Object? value,
  ) {
    final draft = _noticeById(noticeId);
    if (draft == null) return;
    final actionValues = Map<String, dynamic>.from(
      draft.fields[actionId] ?? const <String, dynamic>{},
    );
    if (value == null) {
      actionValues.remove(fieldId);
    } else {
      actionValues[fieldId] = value;
    }
    draft.fields = <String, Map<String, dynamic>>{
      ...draft.fields,
      actionId: actionValues,
    };
    _notify();
  }

  void acknowledgeUncertainNotice(String noticeId) {
    final draft = _noticeById(noticeId);
    if (draft == null) return;
    draft.acknowledgeUncertain();
    _notify();
  }

  Future<bool> respondNotice(
    String noticeId,
    RuntimeNoticeAction action,
  ) async {
    final draft = _noticeById(noticeId);
    if (draft == null ||
        _working ||
        !draft.canRespond(fresh: socketConnected) ||
        !draft.notice.actions.any(
          (candidate) => candidate.actionId == action.actionId,
        ) ||
        !draft.hasValidInput(action)) {
      return false;
    }
    Object? input = draft.payloadFor(action);
    final owner = stringValue(draft.notice.metadata['ownerGeneration']);
    final requestRevision = draft.notice.metadata['requestRevision'];
    if (owner != null &&
        owner.isNotEmpty &&
        requestRevision is num &&
        requestRevision.toInt() > 0) {
      final envelope = <String, dynamic>{
        'ownerGeneration': owner,
        'requestRevision': requestRevision.toInt(),
        'responseOperationId': newClientMessageId(),
      };
      if (input != null) envelope['response'] = input;
      input = envelope;
    }
    draft.begin(action.actionId);
    _working = true;
    _error = null;
    _notify();
    try {
      await api.respondToNotice(
        sessionId: sessionId,
        noticeId: noticeId,
        actionId: action.actionId,
        input: input,
      );
      draft.accepted();
      return true;
    } catch (error) {
      draft.fail(error);
      return false;
    } finally {
      _working = false;
      _notify();
    }
  }

  Future<bool> respondPlan(
    PlanningState target,
    String action, {
    String feedback = '',
  }) {
    final review = target.review;
    if (review == null) return Future<bool>.value(false);
    return _sendPlanning(
      action,
      feedback: feedback,
      reviewId: review.reviewId,
      planId: review.planId,
      planRevision: review.planRevision,
      contentHash: review.contentHash,
      epoch: target.epoch,
    );
  }

  Future<bool> goalAction(String action, {String? objective}) async {
    final state = _goalState;
    if (_working ||
        state == null ||
        state.freshness != 'fresh' ||
        !(state.capabilities?.actions.contains(action) ?? false)) {
      return false;
    }
    _working = true;
    _error = null;
    _notify();
    try {
      return await _executeGoal(
        action: action,
        expectedRevision: state.revision ?? 0,
        objective: objective,
      );
    } finally {
      _working = false;
      _notify();
    }
  }

  Future<bool> _executeGoal({
    required String action,
    required int expectedRevision,
    String? objective,
    List<String> attachmentIds = const <String>[],
  }) async {
    try {
      var response = await api.executeGoal(
        sessionId: sessionId,
        expectedRevision: expectedRevision,
        action: action,
        objective: objective,
        attachmentIds: attachmentIds,
      );
      for (var attempt = 0; attempt < 10; attempt++) {
        if (response.outcome != 'unknown' && response.outcome != 'pending') {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
        response = await api.goalOperation(
          sessionId: sessionId,
          operationId: response.operationId,
        );
      }
      if (response.state != null) _applyGoal(response.state!);
      await refreshGoal();
      if (!response.ok) {
        throw AppException(
          response.message ??
              (response.outcome == 'rejected'
                  ? '目标操作失败。'
                  : '目标操作结果尚不确定，请刷新核对。'),
        );
      }
      return true;
    } on AppException catch (error) {
      _error = error.message;
      return false;
    } catch (error) {
      _error = '目标操作失败：$error';
      return false;
    }
  }

  String? _nativeRecoveryOperationId;
  String? _nativeRecoveryGeneration;
  String? _nativeRecoverySourceRevision;

  bool get hasNativeRecovery => _nativeRecoveryOperationId != null;

  Future<void> continueNativeTask() async {
    if (_nativeHistoryBusy) return;
    final generation = stringValue(_runtimeMetadata['ownerGeneration']);
    if (generation == null || generation.isEmpty) return;
    _nativeHistoryBusy = true;
    _nativeHistoryError = null;
    _notify();
    try {
      if (!(_session?.takeover ?? false)) {
        await api.setTakeover(sessionId, true);
      }
      _nativeRecoveryOperationId ??= newClientMessageId();
      _nativeRecoveryGeneration ??= generation;
      _nativeRecoverySourceRevision ??= stringValue(
        _runtimeMetadata['sourceRevision'],
      );
      for (var attempt = 0; attempt < 360; attempt++) {
        if (_disposed) return;
        final result = await api.recoverSessionRuntime(
          sessionId: sessionId,
          ownerGeneration: generation,
          operationId: _nativeRecoveryOperationId!,
          sourceRevision: _nativeRecoverySourceRevision,
        );
        final phase = stringValue(result['phase']) ?? '';
        if (phase == 'completed') {
          _nativeRecoveryOperationId = null;
          _nativeRecoveryGeneration = null;
          _nativeRecoverySourceRevision = null;
          await refresh();
          return;
        }
        if (phase == 'running') {
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        if (phase == 'rejected' || phase == 'failed') {
          _nativeRecoveryOperationId = null;
          final failure = asJsonMap(result['failure']);
          throw AppException(stringValue(failure['message']) ?? '恢复失败，历史仍可查看。');
        }
        throw const AppException('恢复结果尚未确认，请查询原操作状态。');
      }
      throw const AppException('恢复结果尚未确认，请查询原操作状态。');
    } on AppException catch (error) {
      _nativeHistoryError = error.message;
      await refresh();
    } catch (error) {
      _nativeHistoryError = '恢复失败：$error';
      await refresh();
    } finally {
      _nativeHistoryBusy = false;
      _notify();
    }
  }

  Future<void> endNativeTask() async {
    if (_nativeHistoryBusy) return;
    final generation = stringValue(_runtimeMetadata['ownerGeneration']);
    if (generation == null || generation.isEmpty) return;
    _nativeHistoryBusy = true;
    _nativeHistoryError = null;
    _notify();
    try {
      final result = await api.closeSessionRuntime(
        sessionId: sessionId,
        ownerGeneration: generation,
      );
      if (result['closed'] != true) {
        _nativeHistoryError = '尚未确认执行实例已释放，请刷新状态。';
      }
      await refresh();
    } on AppException catch (error) {
      _nativeHistoryError = error.message;
    } finally {
      _nativeHistoryBusy = false;
      _notify();
    }
  }

  Future<bool> setTakeover(bool enabled) async {
    if (_switchingTakeover) return false;
    _switchingTakeover = true;
    _error = null;
    _notify();
    try {
      final session = await api.setTakeover(sessionId, enabled);
      _session = session;
      app.upsertSession(session);
      return true;
    } on AppException catch (error) {
      _error = error.message;
      return false;
    } finally {
      _switchingTakeover = false;
      _notify();
    }
  }

  Future<void> interrupt() async {
    try {
      await api.interrupt(sessionId);
    } on AppException catch (error) {
      _error = error.message;
      _notify();
    }
  }

  Future<bool> updateSelections({
    String? modelSelectionId,
    String? permissionSelectionId,
  }) async {
    try {
      return await api.updateRuntimeSelections(
        sessionId,
        modelSelectionId: modelSelectionId,
        permissionSelectionId: permissionSelectionId,
      );
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return false;
    }
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
    if (!_openingReady ||
        _session == null ||
        _lastSnapshotRaw.isEmpty ||
        _connection != _ConnectionPhase.connected) {
      return;
    }
    _cacheWriteTimer?.cancel();
    _cacheWriteTimer = Timer(const Duration(milliseconds: 400), () {
      if (!_disposed) unawaited(_writeCurrentCache());
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _reconnectTimer?.cancel();
    _goalPollTimer?.cancel();
    _cacheWriteTimer?.cancel();
    unawaited(_subscription?.cancel());
    unawaited(_channel?.sink.close());
    super.dispose();
  }
}
