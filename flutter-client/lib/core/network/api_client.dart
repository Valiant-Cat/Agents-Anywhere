import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../config.dart';
import '../models.dart';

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

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authenticated = true,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final request = await _httpClient
        .openUrl(method, _apiUri(path, query))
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
      );
    }
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return asJsonMap(decoded);
    return <String, dynamic>{'value': decoded};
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

  Future<Map<String, dynamic>> health() {
    return _request('GET', '/health', authenticated: false);
  }

  Future<Map<String, dynamic>> authConfig() {
    return _request('GET', '/auth/config', authenticated: false);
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

  Future<UserProfile> me() async {
    final json = await _request('GET', '/auth/me');
    return UserProfile.fromJson(json);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _request(
      'POST',
      '/auth/change-password',
      body: <String, dynamic>{
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      },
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
    int limit = 120,
  }) async {
    final results = await Future.wait<Object>(<Future<Object>>[
      _request(
        'GET',
        '/sessions/${Uri.encodeComponent(sessionId)}/snapshot',
        query: <String, String>{'limit': '$limit'},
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
  }) {
    final body = <String, dynamic>{
      'content': content,
      'attachments': const <dynamic>[],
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

  Future<void> interrupt(String sessionId) async {
    await _request(
      'POST',
      '/sessions/${Uri.encodeComponent(sessionId)}/runtime/interrupt',
    );
  }

  Future<SessionSummary> createSession({
    required DashboardProject project,
    required DashboardRuntime runtime,
    required String content,
    required String clientMessageId,
  }) async {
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
        'attachments': const <dynamic>[],
        'clientMessageId': clientMessageId,
      },
    );
    return SessionSummary.fromJson(asJsonMap(json['session']));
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
