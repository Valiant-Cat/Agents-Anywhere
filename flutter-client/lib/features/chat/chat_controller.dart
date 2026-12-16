import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/network/api_client.dart';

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
  bool _loading = true;
  bool _sending = false;
  bool _switchingTakeover = false;
  String? _error;
  bool _socketConnected = false;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  int _generation = 0;
  bool _disposed = false;
  int _lastSequence = 0;

  SessionSummary? get session => _session;
  SessionStatus get status => _status;
  List<TimelineEntry> get items => List<TimelineEntry>.unmodifiable(_items);
  List<RuntimeCommand> get commands => _commands;
  bool get loading => _loading;
  bool get sending => _sending;
  bool get switchingTakeover => _switchingTakeover;
  String? get error => _error;
  bool get socketConnected => _socketConnected;
  bool get canQueueMessages {
    final session = _session;
    return _capabilities.allows(
      'session.queue',
      runtimeId: session?.runtimeId,
      runtimeType: session?.runtimeKind,
    );
  }

  DateTime? get activeStartedAt {
    if (!_status.isBusy) return null;
    for (final item in _items.reversed) {
      if (item.type == 'turn.end') return null;
      if (item.type == 'turn.start') return item.createdAt;
      if (item.createdAt != null && !item.isLocal) return item.createdAt;
    }
    return null;
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    _notify();
    try {
      final snapshot = await api.sessionSnapshot(sessionId);
      _applySnapshot(snapshot, replaceTimeline: true);
      _loading = false;
      _notify();
      unawaited(_connectSocket());
    } on AppException catch (error) {
      _loading = false;
      _error = error.message;
      _notify();
    } catch (error) {
      _loading = false;
      _error = '加载会话失败：$error';
      _notify();
    }
  }

  Future<void> refresh() async {
    _error = null;
    try {
      final snapshot = await api.sessionSnapshot(sessionId);
      _applySnapshot(snapshot, replaceTimeline: false);
      _notify();
    } on AppException catch (error) {
      _error = error.message;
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

  Future<void> _connectSocket() async {
    if (_disposed) return;
    final generation = ++_generation;
    await _subscription?.cancel();
    await _channel?.sink.close();
    _subscription = null;
    _channel = null;
    try {
      final channel = await api.openSessionSocket(sessionId);
      if (_disposed || generation != _generation) {
        await channel.sink.close();
        return;
      }
      _channel = channel;
      _socketConnected = true;
      _notify();
      _subscription = channel.stream.listen(
        _handleSocketFrame,
        onError: (Object _) => _scheduleReconnect(generation),
        onDone: () => _scheduleReconnect(generation),
        cancelOnError: true,
      );
    } catch (_) {
      _socketConnected = false;
      _notify();
      _scheduleReconnect(generation);
    }
  }

  void _scheduleReconnect(int generation) {
    if (_disposed || generation != _generation) return;
    _socketConnected = false;
    _notify();
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 2), () async {
      if (_disposed) return;
      await refresh();
      await _connectSocket();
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
          _status = SessionStatus.parse(state['status']);
        case 'runtime.capability.updated':
          final incoming = CapabilitySet.fromJson(
            asJsonMap(event.payload['capabilitySet'] ?? event.payload),
          );
          if (incoming.revision >= _capabilities.revision) {
            _capabilities = incoming;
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
      // reconnect recovery will reconcile the authoritative snapshot.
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

  Future<bool> send(String text, {RuntimeCommand? command}) async {
    final content = text.trim();
    if ((content.isEmpty && command == null) || _sending) return false;
    if (command == null && _status.isBusy && !canQueueMessages) {
      _error = '当前任务仍在执行，此智能体不支持排队消息';
      _notify();
      return false;
    }
    final clientMessageId = newClientMessageId();
    final pending = TimelineEntry.localUserMessage(
      sessionId: sessionId,
      clientMessageId: clientMessageId,
      text: command == null ? content : '/${command.id} $content'.trim(),
    );
    _items.add(pending);
    _sending = true;
    _error = null;
    _sortItems();
    _notify();

    try {
      final result = command == null
          ? await api.sendMessage(
              sessionId: sessionId,
              content: content,
              clientMessageId: clientMessageId,
              queue: _status.isBusy && canQueueMessages ? 'auto' : null,
            )
          : await api.executeCommand(
              sessionId: sessionId,
              commandId: command.id,
              raw: content,
            );
      final accepted = boolValue(result['ok'], true);
      if (!accepted) {
        final error = asJsonMap(result['error']);
        throw AppException(stringValue(error['message']) ?? '运行时没有接受这条消息');
      }
      _replacePending(
        clientMessageId,
        pending.copyWith(deliveryState: DeliveryState.sent),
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
        queue: _status.isBusy && canQueueMessages ? 'auto' : null,
      );
      if (!boolValue(result['ok'], true)) {
        throw const AppException('运行时没有接受这条消息');
      }
      _replacePending(
        entry.clientMessageId!,
        entry.copyWith(deliveryState: DeliveryState.sent),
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

  Future<void> setTakeover(bool enabled) async {
    if (_switchingTakeover) return;
    _switchingTakeover = true;
    _error = null;
    _notify();
    try {
      final session = await api.setTakeover(sessionId, enabled);
      _session = session;
      app.upsertSession(session);
    } on AppException catch (error) {
      _error = error.message;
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

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _reconnectTimer?.cancel();
    unawaited(_subscription?.cancel());
    unawaited(_channel?.sink.close());
    super.dispose();
  }
}
