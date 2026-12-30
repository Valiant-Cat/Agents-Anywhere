import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config.dart';
import '../model_config.dart';
import '../models.dart';
import '../runtime_config.dart';
import '../session_extensions.dart';
import '../workspace_path.dart';

class ApiClient {
  ApiClient({required String serverUrl, this.token})
    : serverUrl = normalizeServerUrl(serverUrl) {
    _httpClient
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 30);
  }

  final String serverUrl;
  String? token;
  final HttpClient _httpClient = HttpClient();

  static String normalizeServerUrl(String value) {
    var input = value.trim();
    if (input.isEmpty) {
      throw const AppException('请输入服务器地址');
    }
    if (!input.contains('://')) {
      input = 'https://$input';
    }
    final uri = Uri.tryParse(input);
    if (uri == null ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      throw const AppException('服务器地址格式不正确');
    }
    return Uri(
      scheme: uri.scheme.toLowerCase(),
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
    ).toString().replaceFirst(RegExp(r'/$'), '');
  }

  Uri _apiUri(String path, [Map<String, String>? query]) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final base = Uri.parse(
      '$serverUrl${AppConfig.apiNamespace}$normalizedPath',
    );
    return query == null || query.isEmpty
        ? base
        : base.replace(
            queryParameters: <String, String>{
              ...base.queryParameters,
              ...query,
            },
          );
  }

  Uri _rootUri(String path, [Map<String, String>? query]) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final base = Uri.parse('$serverUrl$normalizedPath');
    return query == null || query.isEmpty
        ? base
        : base.replace(
            queryParameters: <String, String>{
              ...base.queryParameters,
              ...query,
            },
          );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
    bool namespaced = true,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final uri = namespaced ? _apiUri(path, query) : _rootUri(path, query);
    final request = await _httpClient
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 20));
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (authenticated) {
      final value = token;
      if (value == null || value.isEmpty) {
        request.close();
        throw const AppException('登录已失效，请重新登录', statusCode: 401);
      }
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $value');
    }
    if (body != null) {
      final encoded = utf8.encode(jsonEncode(body));
      request.headers.contentType = ContentType.json;
      request.contentLength = encoded.length;
      request.add(encoded);
    }

    final response = await request.close().timeout(timeout);
    final bytes = await response
        .fold<List<int>>(<int>[], (buffer, chunk) {
          buffer.addAll(chunk);
          return buffer;
        })
        .timeout(timeout);
    final text = utf8.decode(bytes, allowMalformed: true);
    final decoded = text.trim().isEmpty
        ? <String, dynamic>{}
        : _decodeJson(text);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AppException(
        _errorMessage(decoded, response.reasonPhrase),
        statusCode: response.statusCode,
        serverCode: _errorCode(decoded),
      );
    }
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return asJsonMap(decoded);
    return <String, dynamic>{'value': decoded};
  }

  Future<Map<String, dynamic>> _requestForm(
    String path,
    Map<String, String> values, {
    bool authenticated = false,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final request = await _httpClient
        .postUrl(_apiUri(path))
        .timeout(const Duration(seconds: 20));
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.contentType = ContentType(
      'application',
      'x-www-form-urlencoded',
      charset: 'utf-8',
    );
    if (authenticated) {
      final value = token;
      if (value == null || value.isEmpty) {
        request.close();
        throw const AppException('登录已失效，请重新登录', statusCode: 401);
      }
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $value');
    }
    final encoded = utf8.encode(
      values.entries
          .map(
            (entry) =>
                '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
          )
          .join('&'),
    );
    request.contentLength = encoded.length;
    request.add(encoded);
    final response = await request.close().timeout(timeout);
    final bytes = await response
        .fold<List<int>>(<int>[], (buffer, chunk) {
          buffer.addAll(chunk);
          return buffer;
        })
        .timeout(timeout);
    final decoded = _decodeJson(utf8.decode(bytes, allowMalformed: true));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AppException(
        _errorMessage(decoded, response.reasonPhrase),
        statusCode: response.statusCode,
        serverCode: _errorCode(decoded),
      );
    }
    return asJsonMap(decoded);
  }

  Future<List<Map<String, dynamic>>> uploadAttachments(
    String sessionId,
    List<({String name, String mediaType, List<int> bytes})> files,
  ) async {
    final boundary =
        '----agents-anywhere-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
    final body = BytesBuilder(copy: false);
    for (final file in files) {
      body.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="files"; filename="${_headerSafe(file.name)}"\r\n'
          'Content-Type: ${file.mediaType.isEmpty ? 'application/octet-stream' : file.mediaType}\r\n\r\n',
        ),
      );
      body.add(file.bytes);
      body.add(utf8.encode('\r\n'));
    }
    body.add(utf8.encode('--$boundary--\r\n'));

    final request = await _httpClient
        .postUrl(
          _apiUri('/sessions/${Uri.encodeComponent(sessionId)}/attachments'),
        )
        .timeout(const Duration(seconds: 20));
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${token ?? ''}',
    );
    request.headers.contentType = ContentType(
      'multipart',
      'form-data',
      parameters: <String, String>{'boundary': boundary},
    );
    final bytes = body.takeBytes();
    request.contentLength = bytes.length;
    request.add(bytes);
    final response = await request.close().timeout(const Duration(seconds: 90));
    final responseBytes = await response
        .fold<List<int>>(<int>[], (buffer, chunk) {
          buffer.addAll(chunk);
          return buffer;
        })
        .timeout(const Duration(seconds: 90));
    final decoded = _decodeJson(
      utf8.decode(responseBytes, allowMalformed: true),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AppException(
        _errorMessage(decoded, response.reasonPhrase),
        statusCode: response.statusCode,
        serverCode: _errorCode(decoded),
      );
    }
    return asJsonList(
      asJsonMap(decoded)['attachments'],
    ).map(asJsonMap).toList(growable: false);
  }

  String _headerSafe(String value) {
    return value.replaceAll(RegExp(r'[\r\n"]'), '_');
  }

  Object? _decodeJson(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return <String, dynamic>{'detail': text};
    }
  }

  String _errorMessage(Object? decoded, String fallback) {
    final json = asJsonMap(decoded);
    final detail = json['detail'];
    if (detail is String && detail.trim().isNotEmpty) return detail;
    final detailMap = asJsonMap(detail);
    final message = stringValue(detailMap['message'] ?? json['message']);
    if (message != null && message.trim().isNotEmpty) return message;
    final code = stringValue(detailMap['code']);
    if (code != null && code.trim().isNotEmpty) return code;
    return fallback;
  }

  String? _errorCode(Object? decoded) {
    final json = asJsonMap(decoded);
    final detail = asJsonMap(json['detail']);
    final value =
        stringValue(detail['code']) ??
        stringValue(json['code']) ??
        stringValue(json['error']);
    return value == null || value.trim().isEmpty ? null : value.trim();
  }

  Future<Map<String, dynamic>> health() {
    return _request('GET', '/health', authenticated: false);
  }

  Future<PublicAnnouncement?> announcement() async {
    final json = await _request(
      'GET',
      '/announcement',
      authenticated: false,
      namespaced: false,
    );
    final raw = json['announcement'];
    if (raw is! Map) return null;
    final announcement = PublicAnnouncement.fromJson(asJsonMap(raw));
    return announcement.isDisplayable ? announcement : null;
  }

  Future<AuthConfig> authConfig() async {
    final json = await _request('GET', '/auth/config', authenticated: false);
    return AuthConfig.fromJson(json);
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) {
    return _request(
      'POST',
      '/auth/login',
      authenticated: false,
      body: <String, dynamic>{'email': email.trim(), 'password': password},
    );
  }

  Future<Map<String, dynamic>> oauthToken({
    required String code,
    required String codeVerifier,
  }) {
    return _requestForm('/oauth/token', <String, String>{
      'grant_type': 'authorization_code',
      'code': code,
      'client_id': 'agents-anywhere-mobile',
      'redirect_uri': 'agents-anywhere://oauth/callback',
      'code_verifier': codeVerifier,
    });
  }

  Future<Map<String, dynamic>> requestMobileLogin({
    required MobileLoginPayload payload,
    required String deviceName,
  }) {
    return _request(
      'POST',
      '/auth/mobile-login/request',
      authenticated: false,
      body: <String, dynamic>{
        'userId': payload.userId,
        'loginToken': payload.loginToken,
        'deviceName': deviceName,
      },
    );
  }

  Future<Map<String, dynamic>> mobileLoginStatus(MobileLoginPayload payload) {
    return _request(
      'POST',
      '/auth/mobile-login/status',
      authenticated: false,
      body: <String, dynamic>{'loginToken': payload.loginToken},
    );
  }

  Future<Map<String, dynamic>> exchangeMobileLogin(MobileLoginPayload payload) {
    return _request(
      'POST',
      '/auth/mobile-login/exchange',
      authenticated: false,
      body: <String, dynamic>{
        'userId': payload.userId,
        'loginToken': payload.loginToken,
      },
    );
  }

  Future<UserProfile> me() async {
    final json = await _request('GET', '/auth/me');
    return UserProfile.fromJson(json);
  }

  Future<UserProfile> updateProfile({required String displayName}) async {
    final json = await _request(
      'PUT',
      '/auth/me/profile',
      body: <String, dynamic>{'displayName': displayName.trim()},
    );
    return UserProfile.fromJson(json);
  }

  Future<EmailCodeResult> sendEmailCode({required String email}) async {
    final json = await _request(
      'POST',
      '/auth/email-code',
      body: <String, dynamic>{'email': email.trim(), 'purpose': 'bind'},
    );
    return EmailCodeResult.fromJson(json);
  }

  Future<UserProfile> bindEmail({required String email, String? code}) async {
    final json = await _request(
      'PUT',
      '/auth/me/email',
      body: <String, dynamic>{
        'email': email.trim(),
        if (code != null && code.trim().isNotEmpty) 'code': code.trim(),
      },
    );
    return UserProfile.fromJson(json);
  }

  Future<UserProfile> updateAvatar({required String dataUrl}) async {
    final json = await _request(
      'PUT',
      '/auth/me/avatar',
      body: <String, dynamic>{'avatar': dataUrl},
    );
    return UserProfile.fromJson(json);
  }

  Future<UserProfile> clearAvatar() async {
    final json = await _request('DELETE', '/auth/me/avatar');
    return UserProfile.fromJson(json);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _request(
      'POST',
      '/auth/change-password',
      body: <String, dynamic>{'newPassword': newPassword},
    );
  }

  Future<DashboardData> dashboard() async {
    final responses =
        await Future.wait<Map<String, dynamic>>(<Future<Map<String, dynamic>>>[
          _request('GET', '/connectors'),
          _request('GET', '/projects'),
          _request('GET', '/sessions/list'),
        ]);
    final connectors = asJsonList(responses[0]['connectors'])
        .map(asJsonMap)
        .map(DashboardConnector.fromJson)
        .where((item) => item.id.isNotEmpty)
        .toList(growable: false);
    final runtimeResponses = await Future.wait<Map<String, dynamic>>(
      connectors.map(
        (connector) => _request(
          'GET',
          '/connectors/${Uri.encodeComponent(connector.id)}/runtimes',
        ).catchError((Object _) => <String, dynamic>{}),
      ),
    );

    return DashboardData(
      connectors: connectors,
      projects: asJsonList(responses[1]['projects'])
          .map(asJsonMap)
          .map(DashboardProject.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false),
      sessions: asJsonList(responses[2]['sessions'])
          .map(asJsonMap)
          .map(SessionSummary.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false),
      runtimes: <DashboardRuntime>[
        for (final response in runtimeResponses)
          ...asJsonList(response['runtimes'])
              .map(asJsonMap)
              .map(DashboardRuntime.fromJson)
              .where((item) => item.runtimeId.isNotEmpty),
      ],
    );
  }

  Future<DashboardProject> createProject({
    required String connectorId,
    required String name,
    required String workspacePath,
  }) async {
    final json = await _request(
      'POST',
      '/projects',
      body: <String, dynamic>{
        'connectorId': connectorId,
        'name': name,
        'workspacePath': workspacePath,
        'manuallyCreated': true,
      },
    );
    return DashboardProject.fromJson(asJsonMap(json['project']));
  }

  Future<DashboardProject> updateProject(
    String projectId, {
    String? name,
    bool? pinned,
  }) async {
    final body = <String, dynamic>{if (name != null) 'name': name.trim()};
    if (pinned != null) body['pinned'] = pinned;
    final json = await _request(
      'PATCH',
      '/projects/${Uri.encodeComponent(projectId)}',
      body: body,
    );
    return DashboardProject.fromJson(asJsonMap(json['project']));
  }

  Future<void> deleteProject(String projectId) async {
    await _request('DELETE', '/projects/${Uri.encodeComponent(projectId)}');
  }

  Future<List<SessionSummary>> archiveProjectSessions(
    String projectId, {
    required bool archived,
  }) async {
    final json = await _request(
      'POST',
      '/projects/${Uri.encodeComponent(projectId)}/sessions/archive-all',
      body: <String, dynamic>{
        'archived': archived,
        'scope': archived ? 'active' : 'archived',
      },
    );
    return asJsonList(json['sessions'])
        .map(asJsonMap)
        .map(SessionSummary.fromJson)
        .where((session) => session.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<DashboardConnector> updateConnector(
    String connectorId, {
    required String name,
  }) async {
    final json = await _request(
      'PATCH',
      '/connectors/${Uri.encodeComponent(connectorId)}',
      body: <String, dynamic>{'name': name.trim()},
    );
    return DashboardConnector.fromJson(asJsonMap(json['connector']));
  }

  Future<ConnectorCredential> createConnector({required String name}) async {
    final json = await _request(
      'POST',
      '/connectors',
      body: <String, dynamic>{'name': name.trim()},
    );
    return ConnectorCredential.fromJson(json);
  }

  Future<DashboardConnector> connector(String connectorId) async {
    final json = await _request(
      'GET',
      '/connectors/${Uri.encodeComponent(connectorId)}',
    );
    return DashboardConnector.fromJson(asJsonMap(json['connector']));
  }

  Future<RuntimeTypeListResponse> runtimeTypes(
    String connectorId, {
    bool discover = false,
  }) async {
    final json = await _request(
      discover ? 'POST' : 'GET',
      '/connectors/${Uri.encodeComponent(connectorId)}/runtime-types${discover ? '/discover' : ''}',
    );
    return RuntimeTypeListResponse.fromJson(json);
  }

  Future<List<DashboardRuntime>> listRuntimes(
    String connectorId, {
    bool discover = false,
  }) async {
    final json = await _request(
      discover ? 'POST' : 'GET',
      '/connectors/${Uri.encodeComponent(connectorId)}/runtimes${discover ? '/discover' : ''}',
    );
    return asJsonList(json['runtimes'])
        .map(asJsonMap)
        .map(_runtimeFromJson)
        .where((item) => item.runtimeId.isNotEmpty)
        .toList(growable: false);
  }

  Future<DashboardRuntime> createRuntime({
    required String connectorId,
    required String runtimeType,
    required String name,
    required Map<String, dynamic> config,
    bool active = true,
  }) async {
    final json = await _request(
      'POST',
      '/connectors/${Uri.encodeComponent(connectorId)}/runtimes',
      body: <String, dynamic>{
        'runtimeType': runtimeType,
        'name': name.trim(),
        'config': config,
        'active': active,
      },
    );
    return _runtimeFromJson(json);
  }

  Future<DashboardRuntime> renameRuntime({
    required String connectorId,
    required String runtimeId,
    required String name,
  }) async {
    final json = await _request(
      'PATCH',
      '/connectors/${Uri.encodeComponent(connectorId)}/runtimes/${Uri.encodeComponent(runtimeId)}',
      body: <String, dynamic>{'name': name.trim()},
    );
    return _runtimeFromJson(json);
  }

  Future<DashboardRuntime> updateRuntimeConfig({
    required String connectorId,
    required String runtimeId,
    required Map<String, dynamic> config,
  }) async {
    final json = await _request(
      'PUT',
      '/connectors/${Uri.encodeComponent(connectorId)}/runtimes/${Uri.encodeComponent(runtimeId)}/config',
      body: <String, dynamic>{'config': config},
    );
    return _runtimeFromJson(json);
  }

  Future<DashboardRuntime> updateRuntimeActive({
    required String connectorId,
    required String runtimeId,
    required bool active,
  }) async {
    final json = await _request(
      'PUT',
      '/connectors/${Uri.encodeComponent(connectorId)}/runtimes/${Uri.encodeComponent(runtimeId)}/active',
      body: <String, dynamic>{'active': active},
    );
    return _runtimeFromJson(json);
  }

  Future<DashboardRuntime> deleteRuntimeConfig({
    required String connectorId,
    required String runtimeId,
  }) async {
    final json = await _request(
      'DELETE',
      '/connectors/${Uri.encodeComponent(connectorId)}/runtimes/${Uri.encodeComponent(runtimeId)}/config',
    );
    return _runtimeFromJson(json);
  }

  DashboardRuntime _runtimeFromJson(Map<String, dynamic> json) {
    final value = asJsonMap(json['runtime']);
    return DashboardRuntime.fromJson(value.isEmpty ? json : value);
  }

  Future<PairingClaimResult> claimPairing({
    required String code,
    required String name,
    required String serverUrl,
    required String connectorId,
    required String connectorToken,
  }) async {
    final json = await _request(
      'POST',
      '/pairing/claim',
      body: <String, dynamic>{
        'code': code,
        'name': name,
        'serverUrl': serverUrl,
        'connectorId': connectorId,
        'connectorToken': connectorToken,
      },
    );
    return PairingClaimResult.fromJson(json);
  }

  Future<String?> workspaceHomePath(String connectorId) async {
    final json = await _request(
      'POST',
      '/connectors/${Uri.encodeComponent(connectorId)}/fs/list',
      body: <String, dynamic>{'root': '~', 'path': '.'},
    );
    final result = asJsonMap(json['result']);
    final path = stringValue(result['path']);
    final targetType = stringValue(result['targetType']);
    if (path == null || path.isEmpty) return null;
    if (targetType != null &&
        targetType.isNotEmpty &&
        targetType != 'directory') {
      return null;
    }
    return path;
  }

  Future<Map<String, dynamic>> workspaceDirectory({
    required String connectorId,
    required String root,
    required String path,
  }) async {
    final requestRoot = workspaceRequestRoot(root, path);
    final json = await _request(
      'POST',
      '/connectors/${Uri.encodeComponent(connectorId)}/fs/list',
      body: <String, dynamic>{'root': requestRoot, 'path': path},
    );
    final responseError = nullableJsonMap(json['error']);
    if (boolValue(json['ok'], true) == false && responseError != null) {
      throw AppException(stringValue(responseError['message']) ?? '工作目录暂时不可用');
    }
    return asJsonMap(json['result']);
  }

  Future<Map<String, dynamic>> workspaceReadText({
    required String connectorId,
    required String root,
    required String path,
    int maxBytes = 1048576,
  }) async {
    final requestRoot = workspaceRequestRoot(root, path);
    return _request(
      'POST',
      '/connectors/${Uri.encodeComponent(connectorId)}/fs/readText',
      query: <String, String>{'root': requestRoot},
      body: <String, dynamic>{'path': path, 'maxBytes': maxBytes},
    );
  }

  Future<Map<String, dynamic>> workspacePreviewToken({
    required String connectorId,
    required String root,
    required String path,
  }) async {
    final requestRoot = workspaceRequestRoot(root, path);
    return _request(
      'POST',
      '/connectors/${Uri.encodeComponent(connectorId)}/fs/preview-token',
      query: <String, String>{'root': requestRoot},
      body: <String, dynamic>{'path': path},
    );
  }

  Uri workspacePreviewUri({
    required String previewToken,
    required String name,
    int? line,
    int? column,
  }) {
    final origin = Uri.parse(serverUrl);
    final fragment = Uri(
      path: '/preview',
      queryParameters: <String, String>{
        'previewToken': previewToken,
        'name': name,
        if (line != null) 'line': '$line',
        if (column != null && line != null) 'column': '$column',
      },
    ).toString();
    return Uri.parse('$origin/#$fragment');
  }

  Future<({String name, int size, List<int> bytes})> downloadWorkspaceFile({
    required String connectorId,
    required String root,
    required String path,
  }) async {
    final requestRoot = workspaceRequestRoot(root, path);
    final response = await _request(
      'POST',
      '/connectors/${Uri.encodeComponent(connectorId)}/fs/read',
      query: <String, String>{'root': requestRoot},
      body: <String, dynamic>{'path': path},
    );
    final responseError = nullableJsonMap(response['error']);
    if (boolValue(response['ok'], true) == false && responseError != null) {
      throw AppException(stringValue(responseError['message']) ?? '文件下载失败');
    }
    final transfer = asJsonMap(response['result']);
    final downloadUrl = stringValue(transfer['downloadUrl']);
    final size = intValue(transfer['size'], -1);
    final name = stringValue(transfer['name']) ?? workspaceName(path);
    if (downloadUrl == null || size < 0) {
      throw const AppException('文件下载响应不完整');
    }
    final bytes = await _downloadSameOrigin(downloadUrl);
    if (bytes.length != size) {
      throw const AppException('文件下载不完整，请重新下载');
    }
    return (name: name, size: size, bytes: bytes);
  }

  Future<void> deleteConnector(String connectorId) async {
    await _request('DELETE', '/connectors/${Uri.encodeComponent(connectorId)}');
  }

  Future<Map<String, dynamic>> revokeConnector(String connectorId) {
    return _request(
      'POST',
      '/connectors/${Uri.encodeComponent(connectorId)}/revoke',
    );
  }

  Future<SocketTicket> socketTicket({
    required bool dashboard,
    String? sessionId,
  }) async {
    final json = await _request(
      'POST',
      '/ws-ticket',
      body: <String, dynamic>{
        'clientId': AppConfig.clientId,
        'scope': <String, dynamic>{
          'sessionId': sessionId,
          'dashboard': dashboard,
        },
      },
    );
    return SocketTicket.fromJson(json);
  }

  Future<WebSocketChannel> openDashboardSocket() async {
    final ticket = await socketTicket(dashboard: true);
    return _openSocket('/api/v2/dashboard/ws', ticket.ticket);
  }

  Future<WebSocketChannel> openSessionSocket(String sessionId) async {
    final ticket = await socketTicket(dashboard: false, sessionId: sessionId);
    return _openSocket(
      '/api/v2/sessions/${Uri.encodeComponent(sessionId)}/ws',
      ticket.ticket,
    );
  }

  Future<WebSocketChannel> _openSocket(String path, String ticket) async {
    final base = Uri.parse(serverUrl);
    final socketUri = Uri(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: path,
      queryParameters: <String, String>{'ticket': ticket},
    );
    final channel = WebSocketChannel.connect(socketUri);
    await channel.ready.timeout(const Duration(seconds: 20));
    return channel;
  }

  Future<SessionSnapshot> sessionSnapshot(
    String sessionId, {
    int limit = 100,
    int? turnLimit = 5,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (turnLimit != null) 'turnLimit': '$turnLimit',
    };
    final results = await Future.wait<Object>(<Future<Object>>[
      _request(
        'GET',
        '/sessions/${Uri.encodeComponent(sessionId)}/snapshot',
        query: query,
      ),
      _request(
        'GET',
        '/sessions/${Uri.encodeComponent(sessionId)}/runtime/commands',
      ).catchError((Object _) => <String, dynamic>{}),
    ]);
    final snapshot = results[0] as Map<String, dynamic>;
    final commandsJson = results[1] as Map<String, dynamic>;
    final session = SessionSummary.fromJson(asJsonMap(snapshot['session']));
    final state = asJsonMap(snapshot['state']);
    final timeline = asJsonMap(snapshot['timeline']);
    final items =
        asJsonList(timeline['items'])
            .map(asJsonMap)
            .map(TimelineEntry.fromJson)
            .where((item) => item.id.isNotEmpty)
            .toList()
          ..sort(_compareItems);
    final commands = asJsonList(commandsJson['commands'])
        .map(asJsonMap)
        .map(RuntimeCommand.fromJson)
        .where((item) => item.id.isNotEmpty)
        .toList(growable: false);
    return SessionSnapshot(
      session: session,
      status: SessionStatus.parse(state['status'] ?? session.status.name),
      items: items,
      commands: commands,
      capabilities: CapabilitySet.fromJson(
        asJsonMap(snapshot['effectiveCapabilities']),
      ),
      hasOlder: boolValue(timeline['hasMore']),
      nextSeq: intValue(timeline['nextSeq']),
      raw: snapshot,
    );
  }

  Future<TimelinePage> timelineHistory(
    String sessionId, {
    required int beforeOrderSeq,
    int limit = 100,
    int turnLimit = 5,
  }) async {
    final json = await _request(
      'GET',
      '/sessions/${Uri.encodeComponent(sessionId)}/timeline',
      query: <String, String>{
        'mode': 'history',
        'beforeOrderSeq': '$beforeOrderSeq',
        'limit': '$limit',
        'turnLimit': '$turnLimit',
      },
    );
    final items =
        asJsonList(json['items'])
            .map(asJsonMap)
            .map(TimelineEntry.fromJson)
            .where((item) => item.id.isNotEmpty)
            .toList()
          ..sort(_compareItems);
    return TimelinePage(
      items: items,
      hasMore: boolValue(json['hasMore']),
      nextSeq: intValue(json['nextSeq']),
    );
  }

  static int _compareItems(TimelineEntry left, TimelineEntry right) {
    final byOrder = left.orderSeq.compareTo(right.orderSeq);
    return byOrder == 0 ? left.id.compareTo(right.id) : byOrder;
  }

  Future<Map<String, dynamic>> sendMessage({
    required String sessionId,
    required String content,
    required String clientMessageId,
    String? queue,
    List<String> attachmentIds = const <String>[],
  }) {
    final body = <String, dynamic>{
      'content': content,
      'attachments': attachmentIds
          .map((id) => <String, dynamic>{'fileId': id})
          .toList(growable: false),
      'clientMessageId': clientMessageId,
    };
    if (queue != null) body['queue'] = queue;
    return _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/messages',
      body: body,
    );
  }

  Future<Map<String, dynamic>> executeCommand({
    required String sessionId,
    required String commandId,
    required String raw,
  }) {
    return _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/commands',
      body: <String, dynamic>{
        'command': commandId,
        'args': const <String>[],
        'raw': raw,
      },
    );
  }

  Future<RuntimeSettingsCatalog> runtimeCatalogs(String sessionId) async {
    final encoded = Uri.encodeComponent(sessionId);
    final responses =
        await Future.wait<Map<String, dynamic>>(<Future<Map<String, dynamic>>>[
          _request('GET', '/sessions/$encoded/runtime/catalogs/model'),
          _request('GET', '/sessions/$encoded/runtime/catalogs/permission'),
        ]);
    return RuntimeSettingsCatalog.fromJson(
      modelJson: responses[0],
      permissionJson: responses[1],
    );
  }

  Future<Map<String, dynamic>> connectorDeviceSettings(String connectorId) {
    return _request(
      'GET',
      '/connectors/${Uri.encodeComponent(connectorId)}/device-settings',
    );
  }

  Future<Map<String, dynamic>> updateConnectorDeviceSettings(
    String connectorId, {
    required bool confirmQuitOnShutdown,
  }) {
    return _request(
      'PATCH',
      '/connectors/${Uri.encodeComponent(connectorId)}/device-settings',
      body: <String, dynamic>{'confirmQuitOnShutdown': confirmQuitOnShutdown},
    );
  }

  Future<ModelConfigOverview> modelConfigOverview() async {
    final json = await _request('GET', '/model-profiles');
    return ModelConfigOverview.fromJson(json);
  }

  Future<ModelProfile> createModelProfile({
    required String name,
    required String apiKey,
    String? baseUrl,
    List<ModelOffer>? offers,
  }) async {
    final json = await _request(
      'POST',
      '/model-profiles',
      body: <String, dynamic>{
        'name': name.trim(),
        'apiKey': apiKey.trim(),
        if (baseUrl != null) 'baseUrl': baseUrl.trim(),
        if (offers != null)
          'offers': offers
              .map((offer) => offer.toJson())
              .toList(growable: false),
      },
    );
    return ModelProfile.fromJson(json);
  }

  Future<void> deleteModelProfile(String profileId) async {
    await _request(
      'DELETE',
      '/model-profiles/${Uri.encodeComponent(profileId)}',
    );
  }

  Future<ModelChannelState> modelChannel() async {
    final json = await _request('GET', '/model-config/channel');
    return ModelChannelState.fromJson(json);
  }

  Future<ModelChannelState> setModelChannel(String channel) async {
    final json = await _request(
      'PUT',
      '/model-config/channel',
      body: <String, dynamic>{'channel': channel},
    );
    return ModelChannelState.fromJson(json);
  }

  Future<ModelChannelState> setRuntimeModelChannel(
    ModelTarget target,
    String? channel, {
    bool confirmNativeGlobal = false,
  }) async {
    final json = await _request(
      'PUT',
      '/model-config/channel/runtimes/'
          '${Uri.encodeComponent(target.connectorId)}/'
          '${Uri.encodeComponent(target.runtimeId)}',
      body: <String, dynamic>{
        'channel': channel,
        if (confirmNativeGlobal) 'confirmNativeGlobal': true,
      },
    );
    return ModelChannelState.fromJson(json);
  }

  Future<ModelChannelState> retryModelChannel([ModelTarget? target]) async {
    final json = await _request(
      'POST',
      '/model-config/channel/retry',
      body: <String, dynamic>{
        if (target != null) 'connectorId': target.connectorId,
        if (target != null) 'runtimeId': target.runtimeId,
      },
    );
    return ModelChannelState.fromJson(json);
  }

  Future<ModelChannelState> rotateModelKey(
    String profileId, {
    required bool allowInterrupt,
  }) async {
    final json = await _request(
      'POST',
      '/model-profiles/${Uri.encodeComponent(profileId)}/rotate-key',
      body: <String, dynamic>{'allowInterrupt': allowInterrupt},
    );
    return ModelChannelState.fromJson(json);
  }

  Future<String> beginTokensLink() async {
    final json = await _request('POST', '/integrations/tokens/link');
    return stringValue(json['startUrl']) ?? '';
  }

  Future<TokensAccountInfo> tokensAccount() async {
    final json = await _request('GET', '/integrations/tokens/account');
    return TokensAccountInfo.fromJson(json);
  }

  Future<TokensUsage> tokensUsage({int days = 30}) async {
    final json = await _request(
      'GET',
      '/integrations/tokens/usage',
      query: <String, String>{'days': '$days'},
    );
    return TokensUsage.fromJson(json);
  }

  Future<bool> saveTokensModels(ModelPreferences preferences) async {
    final json = await _request(
      'PUT',
      '/integrations/tokens/models',
      body: preferences.toJson(),
    );
    return boolValue(json['applying']);
  }

  Future<ModelProfile> syncTokens() async {
    final json = await _request('POST', '/integrations/tokens/sync');
    return ModelProfile.fromJson(json);
  }

  Future<bool> unlinkTokens() async {
    final json = await _request('DELETE', '/integrations/tokens/link');
    return boolValue(json['revoked'], true);
  }

  Future<bool> updateRuntimeSelections(
    String sessionId, {
    String? modelSelectionId,
    String? permissionSelectionId,
  }) async {
    final json = await _request(
      'PATCH',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/selections',
      body: <String, dynamic>{
        'selections': <String, dynamic>{
          'model': modelSelectionId,
          'permission': permissionSelectionId,
        },
      },
    );
    return boolValue(json['ok'], true);
  }

  Future<SessionSummary> setTakeover(String sessionId, bool enabled) async {
    final json = await _request(
      enabled ? 'POST' : 'DELETE',
      '/sessions/${Uri.encodeComponent(sessionId)}/takeover',
      timeout: enabled
          ? const Duration(seconds: 45)
          : const Duration(seconds: 120),
    );
    return SessionSummary.fromJson(asJsonMap(json['session']));
  }

  Future<SessionSummary> updateSessionMeta(
    String sessionId, {
    String? title,
    bool? pinned,
    bool? archived,
  }) async {
    final body = <String, dynamic>{if (title != null) 'title': title.trim()};
    if (pinned != null) body['pinned'] = pinned;
    if (archived != null) body['archived'] = archived;
    final json = await _request(
      'PATCH',
      '/sessions/${Uri.encodeComponent(sessionId)}/meta',
      body: body,
    );
    return SessionSummary.fromJson(asJsonMap(json['session']));
  }

  Future<void> markSessionRead(String sessionId) async {
    await _request('POST', '/sessions/read', body: <String>[sessionId]);
  }

  Future<List<SessionSummary>> archiveSessions(
    List<String> sessionIds, {
    required bool archived,
  }) async {
    final json = await _request(
      'POST',
      archived ? '/sessions/archive' : '/sessions/unarchive',
      body: sessionIds,
    );
    return asJsonList(json['sessions'])
        .map(asJsonMap)
        .map(SessionSummary.fromJson)
        .where((session) => session.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<void> interrupt(String sessionId) async {
    await _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/interrupt',
    );
  }

  Future<Map<String, dynamic>> steerMessage({
    required String sessionId,
    required String content,
    required String clientMessageId,
    List<String> attachmentIds = const <String>[],
  }) {
    return _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/steer',
      body: <String, dynamic>{
        'content': content,
        'attachments': attachmentIds
            .map((id) => <String, dynamic>{'fileId': id})
            .toList(growable: false),
        'clientMessageId': clientMessageId,
      },
    );
  }

  Future<RuntimeNoticeSnapshot> runtimeNotices(String sessionId) async {
    final json = await _request(
      'GET',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/notices',
    );
    return RuntimeNoticeSnapshot.fromJson(json);
  }

  Future<Map<String, dynamic>> respondToNotice({
    required String sessionId,
    required String noticeId,
    required String actionId,
    Object? input,
  }) {
    final body = <String, dynamic>{'actionId': actionId};
    if (input != null) body['input'] = input;
    return _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/notices/'
          '${Uri.encodeComponent(noticeId)}/respond',
      body: body,
    );
  }

  Future<SessionQueueState> runtimeQueue(String sessionId) async {
    final json = await _request(
      'GET',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/queue',
    );
    return SessionQueueState.fromJson(json);
  }

  Future<SessionQueueState> updateQueueItem({
    required String sessionId,
    required String messageId,
    required String content,
  }) async {
    final json = await _request(
      'PATCH',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/queue/'
          '${Uri.encodeComponent(messageId)}',
      body: <String, dynamic>{'content': content},
    );
    return SessionQueueState.fromJson(json);
  }

  Future<SessionQueueState> deleteQueueItem({
    required String sessionId,
    required String messageId,
  }) async {
    final json = await _request(
      'DELETE',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/queue/'
          '${Uri.encodeComponent(messageId)}',
    );
    return SessionQueueState.fromJson(json);
  }

  Future<SessionQueueState> retryQueueItem({
    required String sessionId,
    required String messageId,
  }) async {
    final json = await _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/queue/'
          '${Uri.encodeComponent(messageId)}/retry',
    );
    return SessionQueueState.fromJson(json);
  }

  Future<SessionQueueState> sendQueueItemNow({
    required String sessionId,
    required String messageId,
  }) async {
    final json = await _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/queue/'
          '${Uri.encodeComponent(messageId)}/send-now',
    );
    return SessionQueueState.fromJson(json);
  }

  Future<SessionQueueState> resumeQueue(String sessionId) async {
    final json = await _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/queue/resume',
    );
    return SessionQueueState.fromJson(json);
  }

  Future<SessionQueueState> clearQueue(String sessionId) async {
    final json = await _request(
      'DELETE',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/queue',
    );
    return SessionQueueState.fromJson(json);
  }

  Future<GoalState> goalState(String sessionId) async {
    final json = await _request(
      'GET',
      '/sessions/${Uri.encodeComponent(sessionId)}/goal',
    );
    return GoalState.fromJson(json);
  }

  Future<GoalResponse> executeGoal({
    required String sessionId,
    required int expectedRevision,
    required String action,
    String? objective,
    List<String> attachmentIds = const <String>[],
  }) async {
    final body = <String, dynamic>{
      'operationId': newClientMessageId(),
      'expectedRevision': expectedRevision,
      'action': action,
      'attachments': attachmentIds
          .map((id) => <String, dynamic>{'fileId': id})
          .toList(growable: false),
    };
    if (objective != null) body['objective'] = objective;
    final json = await _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/goal',
      body: body,
    );
    return GoalResponse.fromJson(json);
  }

  Future<GoalResponse> goalOperation({
    required String sessionId,
    required String operationId,
  }) async {
    final json = await _request(
      'GET',
      '/sessions/${Uri.encodeComponent(sessionId)}/goal/operations/'
          '${Uri.encodeComponent(operationId)}',
    );
    return GoalResponse.fromJson(json);
  }

  Future<PlanningState> planningState(String sessionId) async {
    final json = await _request(
      'GET',
      '/sessions/${Uri.encodeComponent(sessionId)}/planning',
    );
    return PlanningState.fromJson(json);
  }

  Future<List<PlanDocument>> planDocuments(String sessionId) async {
    final json = await _request(
      'GET',
      '/sessions/${Uri.encodeComponent(sessionId)}/plans',
    );
    final raw = json['value'] is List ? json['value'] : json['plans'];
    return asJsonList(raw)
        .map(asJsonMap)
        .map(PlanDocument.fromJson)
        .where((document) => document.planId.isNotEmpty)
        .toList(growable: false);
  }

  Future<PlanningResponse> executePlanning({
    required String sessionId,
    required String command,
    String? content,
    String? feedback,
    String? reviewId,
    String? planId,
    int? planRevision,
    String? contentHash,
    int? expectedRevision,
    String? epoch,
    List<String> attachmentIds = const <String>[],
  }) async {
    final body = <String, dynamic>{
      'command': command,
      'operationId': newClientMessageId(),
      'attachments': attachmentIds
          .map((id) => <String, dynamic>{'fileId': id})
          .toList(growable: false),
    };
    if (content != null) body['content'] = content;
    if (feedback != null) body['feedback'] = feedback;
    if (reviewId != null) body['reviewId'] = reviewId;
    if (planId != null) body['planId'] = planId;
    if (planRevision != null) body['planRevision'] = planRevision;
    if (contentHash != null) body['contentHash'] = contentHash;
    if (expectedRevision != null) body['expectedRevision'] = expectedRevision;
    if (epoch != null) body['epoch'] = epoch;
    final json = await _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/planning',
      body: body,
    );
    return PlanningResponse.fromJson(json);
  }

  Future<Map<String, dynamic>> recoverSessionRuntime({
    required String sessionId,
    required String ownerGeneration,
    required String operationId,
    String? sourceRevision,
    bool cliExited = false,
  }) {
    final body = <String, dynamic>{
      'operationId': operationId,
      'expectedGeneration': ownerGeneration,
    };
    if (sourceRevision != null) body['sourceRevision'] = sourceRevision;
    if (cliExited) body['cliExited'] = true;
    return _request(
      'POST',
      '/runtime-workflows/sessions/'
          '${Uri.encodeComponent(sessionId)}/recover',
      body: body,
    );
  }

  Future<Map<String, dynamic>> closeSessionRuntime({
    required String sessionId,
    required String ownerGeneration,
  }) {
    return _request(
      'POST',
      '/runtime-workflows/sessions/'
          '${Uri.encodeComponent(sessionId)}/close',
      body: <String, dynamic>{
        'closeOperationId': newClientMessageId(),
        'ownerGeneration': ownerGeneration,
      },
    );
  }

  Future<SessionSummary> createSession({
    required DashboardProject project,
    required DashboardRuntime runtime,
    required String content,
    required String clientMessageId,
    List<String> attachmentIds = const <String>[],
    List<ComposerAttachmentDraft> attachments =
        const <ComposerAttachmentDraft>[],
  }) async {
    final inlineAttachments = <Map<String, dynamic>>[
      for (final attachment in attachments)
        <String, dynamic>{
          'fileId': attachment.id,
          'name': attachment.name,
          'mediaType': attachment.mediaType,
          'size': attachment.bytes.length,
          'sha256': sha256.convert(attachment.bytes).toString(),
          'contentBase64': base64Encode(attachment.bytes),
        },
      for (final id in attachmentIds) <String, dynamic>{'fileId': id},
    ];
    final json = await _request(
      'POST',
      '/sessions/create-and-start',
      timeout: const Duration(seconds: 90),
      body: <String, dynamic>{
        'connectorId': runtime.connectorId,
        'projectId': project.id,
        'runtime': runtime.runtimeKind,
        'runtimeId': runtime.runtimeId,
        'title': null,
        'cwd': project.workspacePath,
        'content': content,
        'selections': const <String, dynamic>{},
        'runtimeOptions': const <String, dynamic>{},
        'attachments': inlineAttachments,
        'clientMessageId': clientMessageId,
      },
    );
    return SessionSummary.fromJson(asJsonMap(json['session']));
  }

  Uri resolveServerUri(String value) {
    final parsed = Uri.tryParse(value);
    if (parsed == null) return Uri.parse(serverUrl);
    if (parsed.hasScheme) return parsed;
    return Uri.parse(serverUrl).resolveUri(parsed);
  }

  Map<String, String> authenticatedHeaders(Uri target) {
    final base = Uri.parse(serverUrl);
    final bearer = token;
    if (bearer == null ||
        bearer.isEmpty ||
        target.host != base.host ||
        target.scheme != base.scheme) {
      return const <String, String>{};
    }
    return <String, String>{'Authorization': 'Bearer $bearer'};
  }

  Future<List<int>> _downloadSameOrigin(String value) async {
    final origin = Uri.parse(serverUrl);
    var target = resolveServerUri(value);
    for (var redirect = 0; redirect < 6; redirect++) {
      final sameOrigin =
          target.scheme == origin.scheme &&
          target.host == origin.host &&
          target.port == origin.port;
      if (!sameOrigin) throw const AppException('下载地址不属于当前服务器');
      final accessToken = token;
      if (accessToken == null || accessToken.isEmpty) {
        throw const AppException('登录已失效，请重新登录', statusCode: 401);
      }
      final request = await _httpClient
          .getUrl(target)
          .timeout(const Duration(seconds: 20));
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $accessToken',
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      final response = await request.close().timeout(
        const Duration(seconds: 90),
      );
      if (response.statusCode >= 300 && response.statusCode < 400) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>();
        if (location == null || location.isEmpty) {
          throw const AppException('下载重定向无效');
        }
        target = target.resolve(location);
        continue;
      }
      final bytes = await response
          .fold<List<int>>(<int>[], (buffer, chunk) {
            buffer.addAll(chunk);
            return buffer;
          })
          .timeout(const Duration(seconds: 120));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AppException(
          '文件下载失败（HTTP ${response.statusCode}）',
          statusCode: response.statusCode,
        );
      }
      return bytes;
    }
    throw const AppException('下载重定向次数过多');
  }

  void close() {
    _httpClient.close(force: true);
  }
}

String newClientMessageId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  final salt = now.toRadixString(36);
  return 'flutter-$salt';
}
