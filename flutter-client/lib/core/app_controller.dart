import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'config.dart';
import 'models.dart';
import 'network/api_client.dart';
import 'runtime_config.dart';
import 'storage/credential_store.dart';
import 'storage/local_cache_store.dart';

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
  final Map<String, String> _workspaceHomes = <String, String>{};
  String? _error;
  String? _restoreConnectionError;
  bool _authenticating = false;
  bool _refreshing = false;
  bool _hasLoadedDashboard = false;
  bool _disposed = false;
  bool _hasPendingSignIn = false;

  WebSocketChannel? _dashboardChannel;
  StreamSubscription<dynamic>? _dashboardSubscription;
  Timer? _reconnectTimer;
  int _socketGeneration = 0;
  LocalCacheStore? _cache;
  String? _cacheScope;
  Timer? _cacheWriteTimer;

  AppBootState get bootState => _bootState;
  UserProfile? get profile => _profile;
  ApiClient? get api => _api;
  String get serverUrl => _serverUrl;
  DashboardData get dashboard => _dashboard;
  String? get error => _error;
  String? get restoreConnectionError => _restoreConnectionError;
  bool get authenticating => _authenticating;
  bool get refreshing => _refreshing;
  bool get hasLoadedDashboard => _hasLoadedDashboard;
  bool get isSignedIn => _bootState == AppBootState.signedIn;
  Map<String, String> get workspaceHomes =>
      Map<String, String>.unmodifiable(_workspaceHomes);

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
      final cachedProfile = await _credentialStore.readProfile(
        serverUrl: stored.serverUrl,
        token: stored.token,
      );
      try {
        _profile = await _api!.me();
        await _credentialStore.writeProfile(
          serverUrl: stored.serverUrl,
          token: stored.token,
          profile: _profile!,
        );
      } catch (error) {
        if ((error is AppException && error.statusCode == 401) ||
            cachedProfile == null) {
          rethrow;
        }
        _profile = cachedProfile;
        _restoreConnectionError = error is AppException
            ? error.message
            : '无法连接服务器：$error';
      }
      await _prepareCache(serverUrl: stored.serverUrl, accountId: _profile!.id);
      await _restoreCachedDashboard();
      _bootState = AppBootState.signedIn;
      _notify();
      await refreshDashboard();
    } on AppException catch (error) {
      if (error.statusCode == 401) {
        await _credentialStore.clear();
      } else {
        _error = error.message;
      }
      _resetSignedOut();
    } catch (error) {
      _error = '无法恢复登录状态：$error';
      _resetSignedOut();
    }
  }

  void _resetSignedOut() {
    _api?.close();
    _api = null;
    _profile = null;
    _hasPendingSignIn = false;
    _serverUrl = AppConfig.defaultServerUrl;
    _dashboard = DashboardData.empty();
    _workspaceHomes.clear();
    _hasLoadedDashboard = false;
    _restoreConnectionError = null;
    _cacheWriteTimer?.cancel();
    final cache = _cache;
    _cache = null;
    _cacheScope = null;
    if (cache != null) unawaited(cache.clear());
    _bootState = AppBootState.signedOut;
    _notify();
  }

  Future<void> _prepareCache({
    required String serverUrl,
    required String accountId,
  }) async {
    final normalized = ApiClient.normalizeServerUrl(serverUrl);
    final scope = '$normalized\u001f$accountId';
    if (_cacheScope == scope) return;
    final previous = _cache;
    _cache = null;
    _cacheScope = scope;
    if (previous != null) await previous.clear();
    _cache = await LocalCacheStore.open(
      serverUrl: normalized,
      accountId: accountId,
    );
  }

  Future<void> _restoreCachedDashboard() async {
    final cache = _cache;
    if (cache == null) return;
    final cached = await cache.readDashboard();
    if (cached == null) return;
    _dashboard = cached;
    _hasLoadedDashboard = true;
  }

  Future<Map<String, dynamic>?> readCachedSession(String sessionId) async {
    final cache = _cache;
    if (cache == null) return null;
    return cache.readSession(sessionId);
  }

  Future<void> cacheSession(
    String sessionId,
    Map<String, dynamic> archive,
  ) async {
    final cache = _cache;
    if (cache == null) return;
    await cache.writeSession(sessionId, archive);
  }

  Future<String?> checkServer(String value) async {
    if (_authenticating) return null;
    _authenticating = true;
    _error = null;
    _notify();
    try {
      final normalized = ApiClient.normalizeServerUrl(value);
      final candidate = ApiClient(serverUrl: normalized);
      try {
        await candidate.health();
      } finally {
        candidate.close();
      }
      return normalized;
    } on AppException catch (error) {
      _error = error.message;
      return null;
    } catch (error) {
      _error = '无法连接服务器：$error';
      return null;
    } finally {
      _authenticating = false;
      _notify();
    }
  }

  Future<bool> loginWithOAuth(String server) async {
    if (_authenticating) return false;
    _authenticating = true;
    _error = null;
    _notify();

    ApiClient? candidate;
    try {
      final normalized = ApiClient.normalizeServerUrl(server);
      candidate = ApiClient(serverUrl: normalized);
      await candidate.health();

      final verifier = _randomUrlSafe(32);
      final challenge = base64Url
          .encode(sha256.convert(utf8.encode(verifier)).bytes)
          .replaceAll('=', '');
      final state = _randomUrlSafe(24);
      final query = Uri(
        queryParameters: <String, String>{
          'response_type': 'code',
          'client_id': AppConfig.clientId,
          'redirect_uri': AppConfig.oauthRedirectUri,
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
          'scope': 'profile',
          'state': state,
        },
      ).query;
      final authorizeUrl = '$normalized/#/mobile-oauth?$query';

      final callback = await FlutterWebAuth2.authenticate(
        url: authorizeUrl,
        callbackUrlScheme: AppConfig.oauthCallbackScheme,
      );
      final code = _oauthCallbackCode(callback, state);
      final response = await candidate.oauthToken(
        code: code,
        codeVerifier: verifier,
      );
      final token =
          stringValue(response['access_token']) ??
          stringValue(response['accessToken']);
      if (token == null || token.isEmpty) {
        throw const AppException('服务器没有返回登录凭据');
      }
      candidate.token = token;
      final profile = await candidate.me();
      await _finishAuthentication(
        normalized: normalized,
        token: token,
        profile: profile,
        candidate: candidate,
      );
      return true;
    } on AppException catch (error) {
      candidate?.close();
      _error = error.message;
      return false;
    } catch (error) {
      candidate?.close();
      final text = error.toString();
      _error = text.toLowerCase().contains('cancel') ? '已取消登录' : '登录失败：$error';
      return false;
    } finally {
      _authenticating = false;
      _notify();
    }
  }

  String _oauthCallbackCode(String callback, String expectedState) {
    final uri = Uri.tryParse(callback);
    if (uri == null ||
        uri.scheme != AppConfig.oauthCallbackScheme ||
        uri.host != 'oauth' ||
        uri.path != '/callback') {
      throw const AppException('登录回调地址无效');
    }
    final stateValues = uri.queryParametersAll['state'] ?? const <String>[];
    if (stateValues.length != 1 || stateValues.single != expectedState) {
      throw const AppException('登录状态校验失败');
    }
    final oauthError = stringValue(uri.queryParameters['error']);
    if (oauthError != null && oauthError.isNotEmpty) {
      throw AppException(
        oauthError == 'access_denied'
            ? '已取消登录'
            : stringValue(uri.queryParameters['error_description']) ??
                  '网页登录失败：$oauthError',
      );
    }
    final codeValues = uri.queryParametersAll['code'] ?? const <String>[];
    if (codeValues.length != 1 || codeValues.single.trim().isEmpty) {
      throw const AppException('服务器没有返回授权码');
    }
    return codeValues.single;
  }

  Future<bool> requestMobileLogin(MobileLoginPayload payload) async {
    if (_authenticating) return false;
    _authenticating = true;
    _error = null;
    _notify();
    try {
      final normalized = ApiClient.normalizeServerUrl(payload.webUrl);
      final candidate = ApiClient(serverUrl: normalized);
      try {
        await candidate.requestMobileLogin(
          payload: payload,
          deviceName: _deviceName,
        );
      } finally {
        candidate.close();
      }
      _serverUrl = normalized;
      return true;
    } on AppException catch (error) {
      _error = error.message;
      return false;
    } catch (error) {
      _error = '无法发起登录：$error';
      return false;
    } finally {
      _authenticating = false;
      _notify();
    }
  }

  Future<Map<String, dynamic>?> mobileLoginStatus(
    MobileLoginPayload payload,
  ) async {
    final normalized = ApiClient.normalizeServerUrl(payload.webUrl);
    final candidate = ApiClient(serverUrl: normalized);
    try {
      return await candidate.mobileLoginStatus(payload);
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    } finally {
      candidate.close();
    }
  }

  Future<bool> exchangeMobileLogin(
    MobileLoginPayload payload, {
    bool enterSignedIn = true,
  }) async {
    if (_authenticating) return false;
    _authenticating = true;
    _error = null;
    _notify();
    final normalized = ApiClient.normalizeServerUrl(payload.webUrl);
    final candidate = ApiClient(serverUrl: normalized);
    try {
      final response = await candidate.exchangeMobileLogin(payload);
      final auth = asJsonMap(response['auth']);
      final token =
          stringValue(auth['accessToken']) ??
          stringValue(auth['access_token']) ??
          stringValue(response['accessToken']);
      if (token == null || token.isEmpty) {
        throw const AppException('服务器没有返回登录凭据');
      }
      candidate.token = token;
      final profile = await candidate.me();
      await _finishAuthentication(
        normalized: normalized,
        token: token,
        profile: profile,
        candidate: candidate,
        enterSignedIn: enterSignedIn,
      );
      return true;
    } on AppException catch (error) {
      candidate.close();
      _error = error.message;
      return false;
    } catch (error) {
      candidate.close();
      _error = '登录失败：$error';
      return false;
    } finally {
      _authenticating = false;
      _notify();
    }
  }

  Future<void> _finishAuthentication({
    required String normalized,
    required String token,
    required UserProfile profile,
    required ApiClient candidate,
    bool enterSignedIn = true,
  }) async {
    await _credentialStore.write(
      StoredCredential(serverUrl: normalized, token: token),
    );
    _api?.close();
    _api = candidate;
    _profile = profile;
    _serverUrl = normalized;
    _error = null;
    _restoreConnectionError = null;
    await _credentialStore.writeProfile(
      serverUrl: normalized,
      token: token,
      profile: profile,
    );
    await _prepareCache(serverUrl: normalized, accountId: profile.id);
    _dashboard = DashboardData.empty();
    _hasLoadedDashboard = false;
    await _restoreCachedDashboard();
    if (enterSignedIn) {
      _hasPendingSignIn = false;
      _bootState = AppBootState.signedIn;
    } else {
      _hasPendingSignIn = true;
    }
    _notify();
    if (enterSignedIn) unawaited(refreshDashboard());
  }

  void completePendingSignIn() {
    if (!_hasPendingSignIn || _api == null || _profile == null) return;
    _hasPendingSignIn = false;
    _bootState = AppBootState.signedIn;
    _notify();
    unawaited(refreshDashboard());
  }

  // Kept for API compatibility. The mobile UI uses OAuth or QR login, matching
  // the Swift client, rather than asking for an account password in the app.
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
      final profile = await candidate.me();
      await _finishAuthentication(
        normalized: normalized,
        token: token,
        profile: profile,
        candidate: candidate,
      );
    } on AppException catch (error) {
      candidate?.close();
      _error = error.message;
    } catch (error) {
      candidate?.close();
      _error = '登录失败：$error';
    } finally {
      _authenticating = false;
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
      _hasLoadedDashboard = true;
      _restoreConnectionError = null;
      _error = null;
      _notify();
      unawaited(_connectDashboardSocket());
    } on AppException catch (error) {
      _refreshing = false;
      if (error.statusCode == 401) {
        await logout(clearRemote: false);
        return;
      }
      _error = error.message;
      _restoreConnectionError = error.message;
      _hasLoadedDashboard = true;
      _notify();
      unawaited(_connectDashboardSocket());
    } catch (error) {
      _refreshing = false;
      _error = '刷新失败：$error';
      _restoreConnectionError = _error;
      _hasLoadedDashboard = true;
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
        _hasLoadedDashboard = true;
        _restoreConnectionError = null;
        _error = null;
        _notify();
      }
    } catch (_) {
      // A malformed frame must not replace the last valid snapshot.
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
    required DashboardRuntime runtime,
    required String content,
    DashboardProject? project,
    String? workspacePath,
    List<String> attachmentIds = const <String>[],
    List<ComposerAttachmentDraft> attachments =
        const <ComposerAttachmentDraft>[],
  }) async {
    final client = _api;
    if (client == null) throw const AppException('尚未登录');
    var normalizedProject = project;
    if (normalizedProject == null) {
      final targetPath = _normalizeRemotePath(workspacePath ?? '');
      if (targetPath.isEmpty) {
        throw const AppException('请选择工作目录');
      }
      for (final candidate in _dashboard.projects) {
        if (candidate.connectorId != runtime.connectorId) continue;
        if (_normalizeRemotePath(candidate.workspacePath) == targetPath) {
          normalizedProject = candidate;
          break;
        }
      }
      if (normalizedProject == null) {
        final name = _workspaceBasename(workspacePath!);
        normalizedProject = await client.createProject(
          connectorId: runtime.connectorId,
          name: name,
          workspacePath: workspacePath,
        );
        _upsertProject(normalizedProject);
      }
    }
    final session = await client.createSession(
      project: normalizedProject,
      runtime: runtime,
      content: content,
      clientMessageId: newClientMessageId(),
      attachmentIds: attachmentIds,
      attachments: attachments,
    );
    _upsertSession(session);
    return session;
  }

  String _normalizeRemotePath(String value) {
    var path = value.trim().replaceAll('\\', '/');
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  String _workspaceBasename(String value) {
    final normalized = _normalizeRemotePath(value);
    final parts = normalized
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? 'Home' : parts.last;
  }

  void upsertSession(SessionSummary session) {
    _upsertSession(session);
  }

  Future<SessionSummary?> renameSession(String sessionId, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      _error = '会话名称不能为空';
      _notify();
      return null;
    }
    return _updateSession(
      sessionId,
      (api) => api.updateSessionMeta(sessionId, title: trimmed),
    );
  }

  Future<SessionSummary?> setSessionPinned(
    String sessionId,
    bool pinned,
  ) async {
    return _updateSession(
      sessionId,
      (api) => api.updateSessionMeta(sessionId, pinned: pinned),
    );
  }

  Future<SessionSummary?> _updateSession(
    String sessionId,
    Future<SessionSummary> Function(ApiClient api) operation,
  ) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final session = await operation(client);
      _upsertSession(session);
      return session;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    } catch (error) {
      _error = '更新会话失败：$error';
      _notify();
      return null;
    }
  }

  Future<bool> setSessionsArchived(
    Iterable<String> sessionIds, {
    required bool archived,
  }) async {
    final ids = sessionIds.toSet().toList(growable: false);
    if (ids.isEmpty) return false;
    final client = _api;
    if (client == null) return false;
    _error = null;
    try {
      final updated = await client.archiveSessions(ids, archived: archived);
      _mergeSessions(updated);
      return true;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return false;
    } catch (error) {
      _error = '更新会话失败：$error';
      _notify();
      return false;
    }
  }

  Future<bool> setSessionArchived(String sessionId, bool archived) {
    return setSessionsArchived(<String>[sessionId], archived: archived);
  }

  Future<DashboardProject?> createProject({
    required String connectorId,
    required String name,
    required String workspacePath,
  }) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final project = await client.createProject(
        connectorId: connectorId,
        name: name,
        workspacePath: workspacePath,
      );
      _upsertProject(project);
      return project;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<DashboardProject?> updateProject(
    String projectId, {
    String? name,
    bool? pinned,
  }) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final project = await client.updateProject(
        projectId,
        name: name,
        pinned: pinned,
      );
      _upsertProject(project);
      return project;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<bool> deleteProject(String projectId) async {
    final client = _api;
    if (client == null) return false;
    _error = null;
    try {
      await client.deleteProject(projectId);
      _dashboard = DashboardData(
        connectors: _dashboard.connectors,
        projects: _dashboard.projects
            .where((project) => project.id != projectId)
            .toList(growable: false),
        sessions: _dashboard.sessions
            .map(
              (session) => session.projectId == projectId
                  ? session.copyWith(clearProjectId: true)
                  : session,
            )
            .toList(growable: false),
        runtimes: _dashboard.runtimes,
      );
      _notify();
      return true;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return false;
    }
  }

  Future<bool> archiveProjectSessions(
    String projectId, {
    required bool archived,
  }) async {
    final client = _api;
    if (client == null) return false;
    _error = null;
    try {
      final updated = await client.archiveProjectSessions(
        projectId,
        archived: archived,
      );
      _mergeSessions(updated);
      return true;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return false;
    }
  }

  Future<DashboardConnector?> renameConnector(
    String connectorId,
    String name,
  ) async {
    final client = _api;
    final trimmed = name.trim();
    if (client == null || trimmed.isEmpty) return null;
    _error = null;
    try {
      final connector = await client.updateConnector(
        connectorId,
        name: trimmed,
      );
      updateConnector(connector);
      return connector;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<bool> deleteConnector(String connectorId) async {
    final client = _api;
    if (client == null) return false;
    _error = null;
    try {
      await client.deleteConnector(connectorId);
      removeConnector(connectorId);
      return true;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return false;
    }
  }

  Future<RuntimeInventory?> runtimeInventory(
    String connectorId, {
    bool discover = false,
  }) async {
    final client = _api;
    if (client == null || connectorId.isEmpty) return null;
    _error = null;
    try {
      final results = await Future.wait<Object>(<Future<Object>>[
        client.runtimeTypes(connectorId, discover: discover),
        client.listRuntimes(connectorId),
      ]);
      final typeResponse = results[0] as RuntimeTypeListResponse;
      final instances = results[1] as List<DashboardRuntime>;
      _replaceConnectorRuntimes(connectorId, instances);
      return RuntimeInventory(
        types: typeResponse.runtimeTypes,
        instances: instances,
      );
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    } catch (error) {
      _error = '读取 Agent 失败：$error';
      _notify();
      return null;
    }
  }

  Future<List<DashboardRuntime>?> discoverRuntimes(String connectorId) async {
    final client = _api;
    if (client == null || connectorId.isEmpty) return null;
    _error = null;
    try {
      final instances = await client.listRuntimes(connectorId, discover: true);
      _replaceConnectorRuntimes(connectorId, instances);
      return instances;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    } catch (error) {
      _error = '重新发现 Agent 失败：$error';
      _notify();
      return null;
    }
  }

  Future<DashboardRuntime?> createRuntime({
    required String connectorId,
    required RuntimeTypeDescriptor type,
    String? name,
    required Map<String, dynamic> config,
    bool newInstance = false,
  }) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final inventory =
          await runtimeInventory(connectorId) ??
          (throw const AppException('无法读取设备上的 Agent 列表'));
      final currentType = inventory.types
          .where((item) => item.id == type.id)
          .firstOrNull;
      if (currentType == null || !currentType.present) {
        throw const AppException('这个 Agent 已不可用，请刷新设备。');
      }
      final configured = inventory.configuredInstances
          .where((item) => item.runtimeKind == type.runtimeTypeId)
          .firstOrNull;
      final normalizedName = name?.trim();
      final named = normalizedName == null || normalizedName.isEmpty
          ? null
          : inventory.instances
                .where(
                  (item) =>
                      item.runtimeKind == type.runtimeTypeId &&
                      item.name == normalizedName,
                )
                .firstOrNull;
      final existing =
          named ??
          (newInstance ? null : configured) ??
          inventory.reconfigurableInstance(currentType);
      if (existing != null) {
        if (existing.configured &&
            existing.active &&
            const <String>{
              'running',
              'starting',
            }.contains(existing.transportStatus)) {
          return existing;
        }
        if (!existing.configured) {
          await client.updateRuntimeConfig(
            connectorId: connectorId,
            runtimeId: existing.runtimeId,
            config: config,
          );
        }
        final started = await client.updateRuntimeActive(
          connectorId: connectorId,
          runtimeId: existing.runtimeId,
          active: true,
        );
        _upsertRuntime(started);
        await runtimeInventory(connectorId);
        return started;
      }
      if (!inventory.canAdd(currentType)) {
        throw const AppException('这个 Agent 的实例数量已达上限。');
      }
      final names = inventory.instances
          .map((item) => item.name.toLowerCase())
          .toSet();
      var suggested = currentType.displayName;
      var suffix = 2;
      while (names.contains(suggested.toLowerCase())) {
        suggested = '${currentType.displayName} $suffix';
        suffix += 1;
      }
      final created = await client.createRuntime(
        connectorId: connectorId,
        runtimeType: currentType.runtimeTypeId,
        name: normalizedName == null || normalizedName.isEmpty
            ? suggested
            : normalizedName,
        config: config,
        active: true,
      );
      _upsertRuntime(created);
      await runtimeInventory(connectorId);
      return created;
    } on AppException catch (error) {
      unawaited(runtimeInventory(connectorId));
      _error = error.message;
      _notify();
      return null;
    } catch (error) {
      unawaited(runtimeInventory(connectorId));
      _error = '添加 Agent 失败：$error';
      _notify();
      return null;
    }
  }

  Future<DashboardRuntime?> saveRuntimeConfig({
    required String connectorId,
    required String runtimeId,
    required Map<String, dynamic> config,
  }) {
    return _mutateRuntime(
      connectorId,
      () => _api!.updateRuntimeConfig(
        connectorId: connectorId,
        runtimeId: runtimeId,
        config: config,
      ),
    );
  }

  Future<DashboardRuntime?> setRuntimeActive({
    required String connectorId,
    required String runtimeId,
    required bool active,
  }) {
    return _mutateRuntime(
      connectorId,
      () => _api!.updateRuntimeActive(
        connectorId: connectorId,
        runtimeId: runtimeId,
        active: active,
      ),
    );
  }

  Future<DashboardRuntime?> deleteRuntimeConfig({
    required String connectorId,
    required String runtimeId,
  }) {
    return _mutateRuntime(
      connectorId,
      () => _api!.deleteRuntimeConfig(
        connectorId: connectorId,
        runtimeId: runtimeId,
      ),
    );
  }

  Future<DashboardRuntime?> renameRuntime({
    required String connectorId,
    required String runtimeId,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      _error = '实例名称不能为空';
      _notify();
      return null;
    }
    return _mutateRuntime(
      connectorId,
      () => _api!.renameRuntime(
        connectorId: connectorId,
        runtimeId: runtimeId,
        name: trimmed,
      ),
    );
  }

  Future<bool> hasConfiguredAgents(
    Iterable<DashboardConnector> connectors,
  ) async {
    final client = _api;
    if (client == null) return false;
    for (final connector in connectors) {
      final runtimes = await client.listRuntimes(connector.id);
      if (runtimes.any((item) => item.configured)) return true;
    }
    return false;
  }

  Future<DashboardRuntime?> _mutateRuntime(
    String connectorId,
    Future<DashboardRuntime> Function() operation,
  ) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final runtime = await operation();
      _upsertRuntime(runtime);
      await runtimeInventory(connectorId);
      return runtime;
    } on AppException catch (error) {
      unawaited(runtimeInventory(connectorId));
      _error = error.message;
      _notify();
      return null;
    } catch (error) {
      unawaited(runtimeInventory(connectorId));
      _error = 'Agent 操作失败：$error';
      _notify();
      return null;
    }
  }

  void _upsertRuntime(DashboardRuntime runtime) {
    final byId = <String, DashboardRuntime>{
      for (final item in _dashboard.runtimes) item.runtimeId: item,
      runtime.runtimeId: runtime,
    };
    _dashboard = _dashboard.copyWith(
      runtimes: byId.values.toList(growable: false),
    );
    _notify();
  }

  void _replaceConnectorRuntimes(
    String connectorId,
    List<DashboardRuntime> runtimes,
  ) {
    _dashboard = _dashboard.copyWith(
      runtimes: <DashboardRuntime>[
        ..._dashboard.runtimes.where((item) => item.connectorId != connectorId),
        ...runtimes,
      ],
    );
    _notify();
  }

  Future<Map<String, dynamic>?> rotateConnectorCredential(
    String connectorId,
  ) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final response = await client.revokeConnector(connectorId);
      final connector = asJsonMap(response['connector']);
      if (connector.isNotEmpty) {
        updateConnector(DashboardConnector.fromJson(connector));
      }
      return response;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<ConnectorCredential?> createDevicePairing(String name) async {
    final client = _api;
    final trimmed = name.trim();
    if (client == null || trimmed.isEmpty) return null;
    _error = null;
    try {
      final credential = await client.createConnector(name: trimmed);
      updateConnector(credential.connector);
      return credential;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    } catch (error) {
      _error = '创建配对失败：$error';
      _notify();
      return null;
    }
  }

  Future<DashboardConnector?> claimDevicePairing({
    required String code,
    required String name,
    required String connectorId,
    required String connectorToken,
  }) async {
    final client = _api;
    if (client == null) return null;
    final normalized = code.replaceAll(RegExp(r'[^0-9]'), '');
    if (normalized.length != 6) {
      _error = '请输入 6 位配对码';
      _notify();
      return null;
    }
    _error = null;
    try {
      final result = await client.claimPairing(
        code: normalized,
        name: name,
        serverUrl: _serverUrl,
        connectorId: connectorId,
        connectorToken: connectorToken,
      );
      final connector = result.connector;
      if (!result.claimed || connector == null) {
        throw const AppException('配对码无效或已过期');
      }
      updateConnector(connector);
      return connector;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    } catch (error) {
      _error = '连接设备失败：$error';
      _notify();
      return null;
    }
  }

  Future<String?> resolveWorkspaceHome(String connectorId) async {
    final cached = _workspaceHomes[connectorId];
    if (cached != null && cached.isNotEmpty) return cached;
    final client = _api;
    if (client == null || connectorId.isEmpty) return null;
    try {
      final path = await client.workspaceHomePath(connectorId);
      if (path == null || path.isEmpty) return null;
      _workspaceHomes[connectorId] = path;
      _notify();
      return path;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<UserProfile?> updateProfileName(String displayName) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final profile = await client.updateProfile(displayName: displayName);
      _adoptProfile(profile);
      return profile;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<AuthConfig?> authConfig() async {
    final client = _api;
    if (client == null) return null;
    try {
      return await client.authConfig();
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<EmailCodeResult?> sendEmailCode(String email) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      return await client.sendEmailCode(email: email);
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<UserProfile?> bindEmail({required String email, String? code}) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final profile = await client.bindEmail(email: email, code: code);
      _adoptProfile(profile);
      return profile;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<UserProfile?> updateAccountAvatar(String dataUrl) async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final profile = await client.updateAvatar(dataUrl: dataUrl);
      _adoptProfile(profile);
      return profile;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<UserProfile?> clearAccountAvatar() async {
    final client = _api;
    if (client == null) return null;
    _error = null;
    try {
      final profile = await client.clearAvatar();
      _adoptProfile(profile);
      return profile;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  Future<UserProfile?> refreshAccount() async {
    final client = _api;
    if (client == null) return null;
    try {
      final profile = await client.me();
      _adoptProfile(profile);
      return profile;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return null;
    }
  }

  void _adoptProfile(UserProfile profile) {
    _profile = profile;
    _error = null;
    _notify();
  }

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final client = _api;
    if (client == null) return false;
    _error = null;
    try {
      await client.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return true;
    } on AppException catch (error) {
      _error = error.message;
      _notify();
      return false;
    }
  }

  void _upsertProject(DashboardProject project) {
    final byId = <String, DashboardProject>{
      for (final item in _dashboard.projects) item.id: item,
      project.id: project,
    };
    _dashboard = DashboardData(
      connectors: _dashboard.connectors,
      projects: byId.values.toList(growable: false),
      sessions: _dashboard.sessions,
      runtimes: _dashboard.runtimes,
    );
    _notify();
  }

  void _mergeSessions(Iterable<SessionSummary> sessions) {
    final byId = <String, SessionSummary>{
      for (final item in _dashboard.sessions) item.id: item,
    };
    for (final session in sessions) {
      byId[session.id] = session;
    }
    _dashboard = DashboardData(
      connectors: _dashboard.connectors,
      projects: _dashboard.projects,
      sessions: byId.values.toList(growable: false),
      runtimes: _dashboard.runtimes,
    );
    _notify();
  }

  void updateConnector(DashboardConnector connector) {
    _dashboard = DashboardData(
      connectors: <DashboardConnector>[
        for (final item in _dashboard.connectors)
          if (item.id == connector.id) connector else item,
      ],
      projects: _dashboard.projects,
      sessions: _dashboard.sessions,
      runtimes: _dashboard.runtimes,
    );
    _notify();
  }

  void removeConnector(String connectorId) {
    _dashboard = DashboardData(
      connectors: _dashboard.connectors
          .where((item) => item.id != connectorId)
          .toList(growable: false),
      projects: _dashboard.projects
          .where((item) => item.connectorId != connectorId)
          .toList(growable: false),
      sessions: _dashboard.sessions
          .where((item) => item.connectorId != connectorId)
          .toList(growable: false),
      runtimes: _dashboard.runtimes
          .where((item) => item.connectorId != connectorId)
          .toList(growable: false),
    );
    _notify();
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
    _cacheWriteTimer?.cancel();
    await _dashboardSubscription?.cancel();
    await _dashboardChannel?.sink.close();
    _dashboardSubscription = null;
    _dashboardChannel = null;
    if (clearRemote) await _credentialStore.clear();
    final cache = _cache;
    _cache = null;
    _cacheScope = null;
    if (cache != null) await cache.clear();
    _api?.close();
    _api = null;
    _profile = null;
    _hasPendingSignIn = false;
    _dashboard = DashboardData.empty();
    _workspaceHomes.clear();
    _hasLoadedDashboard = false;
    _restoreConnectionError = null;
    _serverUrl = AppConfig.defaultServerUrl;
    _bootState = AppBootState.signedOut;
    _error = null;
    _notify();
  }

  String get _deviceName {
    final name = Platform.localHostname.trim();
    if (name.isNotEmpty) return name;
    return Platform.isIOS ? 'iPhone' : 'Android';
  }

  String _randomUrlSafe(int bytes) {
    final random = Random.secure();
    return base64Url
        .encode(List<int>.generate(bytes, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
    if (_cache == null ||
        !_hasLoadedDashboard ||
        _bootState != AppBootState.signedIn) {
      return;
    }
    _cacheWriteTimer?.cancel();
    _cacheWriteTimer = Timer(const Duration(milliseconds: 300), () {
      final cache = _cache;
      if (cache != null && !_disposed) {
        unawaited(cache.writeDashboard(_dashboard));
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _socketGeneration++;
    _reconnectTimer?.cancel();
    _cacheWriteTimer?.cancel();
    unawaited(_dashboardSubscription?.cancel());
    unawaited(_dashboardChannel?.sink.close());
    _api?.close();
    super.dispose();
  }
}
