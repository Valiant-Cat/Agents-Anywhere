import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'config.dart';
import 'models.dart';
import 'network/api_client.dart';
import 'storage/credential_store.dart';

enum AppBootState { restoring, signedOut, signedIn }

class AppController extends ChangeNotifier {
  AppController({CredentialStore? credentialStore})
    : _credentialStore = credentialStore ?? CredentialStore();

  final CredentialStore _credentialStore;

  AppBootState _bootState = AppBootState.restoring;
  UserProfile? _profile;
  ApiClient? _api;
  String _serverUrl = AppConfig.defaultServerUrl;
  DashboardData _dashboard = DashboardData.empty();
  String? _error;
  bool _authenticating = false;
  bool _refreshing = false;
  bool _disposed = false;

  WebSocketChannel? _dashboardChannel;
  StreamSubscription<dynamic>? _dashboardSubscription;
  Timer? _reconnectTimer;
  int _socketGeneration = 0;

  AppBootState get bootState => _bootState;
  UserProfile? get profile => _profile;
  ApiClient? get api => _api;
  String get serverUrl => _serverUrl;
  DashboardData get dashboard => _dashboard;
  String? get error => _error;
  bool get authenticating => _authenticating;
  bool get refreshing => _refreshing;
  bool get isSignedIn => _bootState == AppBootState.signedIn;

  Future<void> initialize() async {
    try {
      final stored = await _credentialStore.read();
      if (stored == null) {
        _bootState = AppBootState.signedOut;
        _notify();
        return;
      }
      _serverUrl = stored.serverUrl;
      _api = ApiClient(serverUrl: stored.serverUrl, token: stored.token);
      _profile = await _api!.me();
      _bootState = AppBootState.signedIn;
      _notify();
      await refreshDashboard();
    } on AppException catch (error) {
      if (error.statusCode == 401) {
        await _credentialStore.clear();
      } else {
        _error = error.message;
      }
      _api?.close();
      _api = null;
      _profile = null;
      _serverUrl = AppConfig.defaultServerUrl;
      _bootState = AppBootState.signedOut;
      _notify();
    } catch (error) {
      _error = '无法恢复登录状态：$error';
      _api?.close();
      _api = null;
      _profile = null;
      _bootState = AppBootState.signedOut;
      _notify();
    }
  }

  Future<void> login({
    required String serverUrl,
    required String email,
    required String password,
  }) async {
    if (_authenticating) return;
    _authenticating = true;
    _error = null;
    _notify();

    ApiClient? candidate;
    try {
      final normalized = ApiClient.normalizeServerUrl(serverUrl);
      candidate = ApiClient(serverUrl: normalized);
      await candidate.health();
      final auth = await candidate.login(email: email, password: password);
      final token = stringValue(auth['accessToken']);
      if (token == null || token.isEmpty) {
        throw const AppException('服务器没有返回登录凭据');
      }
      candidate.token = token;
      final profile = UserProfile.fromJson(auth);
      await _credentialStore.write(
        StoredCredential(serverUrl: normalized, token: token),
      );
      _api?.close();
      _api = candidate;
      _profile = profile;
      _serverUrl = normalized;
      _bootState = AppBootState.signedIn;
      _authenticating = false;
      _notify();
      await refreshDashboard();
    } on AppException catch (error) {
      candidate?.close();
      _authenticating = false;
      _error = error.message;
      _notify();
    } catch (error) {
      candidate?.close();
      _authenticating = false;
      _error = '登录失败：$error';
      _notify();
    }
  }

  Future<void> refreshDashboard() async {
    final client = _api;
    if (client == null || _refreshing) return;
    _refreshing = true;
    _error = null;
    _notify();
    try {
      _dashboard = await client.dashboard();
      _refreshing = false;
      _notify();
      unawaited(_connectDashboardSocket());
    } on AppException catch (error) {
      _refreshing = false;
      if (error.statusCode == 401) {
        await logout(clearRemote: false);
        return;
      }
      _error = error.message;
      _notify();
      unawaited(_connectDashboardSocket());
    } catch (error) {
      _refreshing = false;
      _error = '刷新失败：$error';
      _notify();
      unawaited(_connectDashboardSocket());
    }
  }

  Future<void> _connectDashboardSocket() async {
    final client = _api;
    if (client == null || _bootState != AppBootState.signedIn) return;
    final generation = ++_socketGeneration;
    _reconnectTimer?.cancel();
    await _dashboardSubscription?.cancel();
    await _dashboardChannel?.sink.close();
    _dashboardSubscription = null;
    _dashboardChannel = null;

    try {
      final channel = await client.openDashboardSocket();
      if (generation != _socketGeneration ||
          _bootState != AppBootState.signedIn) {
        await channel.sink.close();
        return;
      }
      _dashboardChannel = channel;
      _dashboardSubscription = channel.stream.listen(
        _handleDashboardFrame,
        onError: (Object _) => _scheduleDashboardReconnect(generation),
        onDone: () => _scheduleDashboardReconnect(generation),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleDashboardReconnect(generation);
    }
  }

  void _handleDashboardFrame(dynamic raw) {
    try {
      final value = raw is String ? jsonDecode(raw) : raw;
      final json = asJsonMap(value);
      if (stringValue(json['type']) == 'keepalive' || json.isEmpty) return;
      if (stringValue(json['type']) == 'dashboard.snapshot') {
        _dashboard = DashboardData.fromSnapshot(json);
        _error = null;
        _notify();
      }
    } catch (_) {
      // A malformed frame should not replace the last valid dashboard.
    }
  }

  void _scheduleDashboardReconnect(int generation) {
    if (_disposed ||
        generation != _socketGeneration ||
        _bootState != AppBootState.signedIn) {
      return;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed) unawaited(_connectDashboardSocket());
    });
  }

  Future<SessionSummary> createSession({
    required DashboardProject project,
    required DashboardRuntime runtime,
    required String content,
  }) async {
    final client = _api;
    if (client == null) throw const AppException('尚未登录');
    final session = await client.createSession(
      project: project,
      runtime: runtime,
      content: content,
      clientMessageId: newClientMessageId(),
    );
    _upsertSession(session);
    return session;
  }

  void upsertSession(SessionSummary session) {
    _upsertSession(session);
  }

  void _upsertSession(SessionSummary session) {
    final byId = <String, SessionSummary>{
      for (final item in _dashboard.sessions) item.id: item,
    };
    byId[session.id] = session;
    _dashboard = DashboardData(
      connectors: _dashboard.connectors,
      projects: _dashboard.projects,
      sessions: byId.values.toList(growable: false),
      runtimes: _dashboard.runtimes,
    );
    _notify();
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  Future<void> logout({bool clearRemote = true}) async {
    _socketGeneration++;
    _reconnectTimer?.cancel();
    await _dashboardSubscription?.cancel();
    await _dashboardChannel?.sink.close();
    _dashboardSubscription = null;
    _dashboardChannel = null;
    if (clearRemote) {
      await _credentialStore.clear();
    }
    _api?.close();
    _api = null;
    _profile = null;
    _dashboard = DashboardData.empty();
    _serverUrl = AppConfig.defaultServerUrl;
    _bootState = AppBootState.signedOut;
    _error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _socketGeneration++;
    _reconnectTimer?.cancel();
    unawaited(_dashboardSubscription?.cancel());
    unawaited(_dashboardChannel?.sink.close());
    _api?.close();
    super.dispose();
  }
}
