import 'dart:async';

Map<String, dynamic> asJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, value) => MapEntry(key.toString(), value));
  }
  return const <String, dynamic>{};
}

List<dynamic> asJsonList(Object? value) {
  return value is List ? value : const <dynamic>[];
}

String? stringValue(Object? value) {
  if (value == null) return null;
  if (value is String) return value;
  return value.toString();
}

int intValue(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

bool boolValue(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value == 1 || value == '1' || value == 'true') return true;
  if (value == 0 || value == '0' || value == 'false') return false;
  return fallback;
}

DateTime? parseDate(Object? value) {
  final raw = stringValue(value);
  if (raw == null || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

enum RuntimePresence {
  online,
  offline,
  unknown;

  static RuntimePresence parse(Object? value) {
    return switch (stringValue(value)) {
      'online' => RuntimePresence.online,
      'offline' => RuntimePresence.offline,
      _ => RuntimePresence.unknown,
    };
  }
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    required this.email,
    required this.role,
    this.avatar,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: stringValue(json['userId'] ?? json['id']) ?? '',
      displayName: stringValue(json['displayName']) ?? '',
      email: stringValue(json['email']),
      role: stringValue(json['role']) ?? 'member',
      avatar: stringValue(json['avatar']),
    );
  }

  final String id;
  final String displayName;
  final String? email;
  final String role;
  final String? avatar;

  String get label {
    if (displayName.trim().isNotEmpty) return displayName;
    final address = email?.trim();
    if (address != null && address.isNotEmpty) return address;
    return 'Agents Anywhere';
  }

  String get initials {
    final source = label.trim();
    if (source.isEmpty) return 'AA';
    final chunks = source
        .split(RegExp(r'\s+'))
        .where((item) => item.isNotEmpty);
    if (chunks.length > 1) {
      return chunks
          .take(2)
          .map((item) => String.fromCharCode(item.runes.first))
          .join()
          .toUpperCase();
    }
    return source
        .substring(0, source.length > 2 ? 2 : source.length)
        .toUpperCase();
  }
}

class AuthSession {
  const AuthSession({
    required this.token,
    required this.profile,
    required this.serverUrl,
  });

  final String token;
  final UserProfile profile;
  final String serverUrl;
}

class DashboardConnector {
  const DashboardConnector({
    required this.id,
    required this.name,
    required this.kind,
    required this.status,
    required this.deviceOs,
    required this.lastSeenAt,
  });

  factory DashboardConnector.fromJson(Map<String, dynamic> json) {
    return DashboardConnector(
      id: stringValue(json['id']) ?? '',
      name: stringValue(json['name']) ?? '未命名设备',
      kind: stringValue(json['connectorKind']) ?? 'unknown',
      status: RuntimePresence.parse(json['status']),
      deviceOs: stringValue(json['deviceOs']),
      lastSeenAt: parseDate(json['lastSeenAt']),
    );
  }

  final String id;
  final String name;
  final String kind;
  final RuntimePresence status;
  final String? deviceOs;
  final DateTime? lastSeenAt;

  bool get online => status == RuntimePresence.online;
}

class DashboardProject {
  const DashboardProject({
    required this.id,
    required this.connectorId,
    required this.name,
    required this.workspacePath,
    required this.pinned,
    required this.activeSessionCount,
    required this.archivedSessionCount,
    required this.lastActivityAt,
  });

  factory DashboardProject.fromJson(Map<String, dynamic> json) {
    final counts = asJsonMap(json['sidebarSessionCounts']);
    return DashboardProject(
      id: stringValue(json['id']) ?? '',
      connectorId: stringValue(json['connectorId']) ?? '',
      name: stringValue(json['name']) ?? '未命名项目',
      workspacePath: stringValue(json['workspacePath']) ?? '',
      pinned: boolValue(json['pinned']),
      activeSessionCount: intValue(
        counts['active'] ?? json['activeSessionCount'],
      ),
      archivedSessionCount: intValue(counts['archived']),
      lastActivityAt: parseDate(json['lastActivityAt']),
    );
  }

  final String id;
  final String connectorId;
  final String name;
  final String workspacePath;
  final bool pinned;
  final int activeSessionCount;
  final int archivedSessionCount;
  final DateTime? lastActivityAt;
}

class DashboardRuntime {
  const DashboardRuntime({
    required this.connectorId,
    required this.runtimeId,
    required this.runtimeKind,
    required this.name,
    required this.displayName,
    required this.typeDisplayName,
    required this.transportStatus,
    required this.configured,
    required this.active,
    required this.capabilities,
  });

  factory DashboardRuntime.fromJson(Map<String, dynamic> json) {
    return DashboardRuntime(
      connectorId: stringValue(json['connectorId']) ?? '',
      runtimeId:
          stringValue(json['runtimeId']) ?? stringValue(json['runtime']) ?? '',
      runtimeKind: stringValue(json['runtimeType']) ?? '',
      name: stringValue(json['name']) ?? '',
      displayName:
          stringValue(json['displayName']) ??
          stringValue(json['name']) ??
          'Agent',
      typeDisplayName:
          stringValue(json['typeDisplayName']) ??
          stringValue(json['runtimeType']) ??
          'Agent',
      transportStatus: stringValue(json['status']) ?? 'unknown',
      configured: boolValue(json['configured'], true),
      active: boolValue(json['active'], true),
      capabilities: asJsonMap(
        json['capabilities'],
      ).map((key, value) => MapEntry(key, boolValue(value))),
    );
  }

  final String connectorId;
  final String runtimeId;
  final String runtimeKind;
  final String name;
  final String displayName;
  final String typeDisplayName;
  final String transportStatus;
  final bool configured;
  final bool active;
  final Map<String, bool> capabilities;

  bool get usable =>
      configured &&
      active &&
      !const {'stopped', 'unavailable', 'error'}.contains(transportStatus);
}

enum SessionStatus {
  idle,
  waiting,
  waitingApproval,
  pending,
  running,
  stopping,
  blocked,
  error,
  disconnected,
  unknown;

  static SessionStatus parse(Object? raw) {
    return switch (stringValue(raw)) {
      'idle' => SessionStatus.idle,
      'waiting' => SessionStatus.waiting,
      'waiting_approval' => SessionStatus.waitingApproval,
      'pending' => SessionStatus.pending,
      'running' => SessionStatus.running,
      'stopping' => SessionStatus.stopping,
      'blocked' => SessionStatus.blocked,
      'error' => SessionStatus.error,
      'disconnected' => SessionStatus.disconnected,
      _ => SessionStatus.unknown,
    };
  }

  bool get isBusy => const {
    SessionStatus.waiting,
    SessionStatus.waitingApproval,
    SessionStatus.pending,
    SessionStatus.running,
    SessionStatus.stopping,
  }.contains(this);
}

class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.connectorId,
    required this.projectId,
    required this.runtimeId,
    required this.runtimeKind,
    required this.runtimeName,
    required this.externalSessionId,
    required this.title,
    required this.cwd,
    required this.status,
    required this.takeover,
    required this.connectorStatus,
    required this.pinned,
    required this.archived,
    required this.unread,
    required this.lastReadSeq,
    required this.updatedSeq,
    required this.lastActivityAt,
    required this.sortAt,
    required this.canRename,
  });

  factory SessionSummary.fromJson(Map<String, dynamic> json) {
    return SessionSummary(
      id: stringValue(json['id']) ?? '',
      connectorId: stringValue(json['connectorId']) ?? '',
      projectId: stringValue(json['projectId']),
      runtimeId: stringValue(json['runtimeId'] ?? json['runtime']) ?? '',
      runtimeKind: stringValue(json['runtimeType'] ?? json['runtime']),
      runtimeName:
          stringValue(json['runtimeName']) ??
          stringValue(json['runtimeTypeDisplayName']),
      externalSessionId: stringValue(json['externalSessionId']),
      title: stringValue(json['title']),
      cwd: stringValue(json['cwd']),
      status: SessionStatus.parse(json['status']),
      takeover: boolValue(json['takeover']),
      connectorStatus: RuntimePresence.parse(json['connectorStatus']),
      pinned: boolValue(json['pinned']),
      archived: boolValue(json['archived'] ?? json['userArchived']),
      unread: boolValue(json['unread']),
      lastReadSeq: intValue(json['lastReadSeq']),
      updatedSeq: intValue(json['updatedSeq']),
      lastActivityAt: parseDate(json['lastActivityAt'] ?? json['lastItemAt']),
      sortAt: parseDate(json['sortAt'] ?? json['lastActivityAt']),
      canRename: json['canRename'] == null
          ? null
          : boolValue(json['canRename']),
    );
  }

  final String id;
  final String connectorId;
  final String? projectId;
  final String runtimeId;
  final String? runtimeKind;
  final String? runtimeName;
  final String? externalSessionId;
  final String? title;
  final String? cwd;
  final SessionStatus status;
  final bool takeover;
  final RuntimePresence connectorStatus;
  final bool pinned;
  final bool archived;
  final bool unread;
  final int lastReadSeq;
  final int updatedSeq;
  final DateTime? lastActivityAt;
  final DateTime? sortAt;
  final bool? canRename;

  String get displayTitle {
    final value = title?.trim();
    if (value != null && value.isNotEmpty) return value;
    return runtimeName?.trim().isNotEmpty == true ? runtimeName! : '未命名会话';
  }

  String get statusLabel {
    return switch (status) {
      SessionStatus.idle => '空闲',
      SessionStatus.waiting => '等待中',
      SessionStatus.waitingApproval => '等待授权',
      SessionStatus.pending => '排队中',
      SessionStatus.running => '正在执行',
      SessionStatus.stopping => '正在停止',
      SessionStatus.blocked => '已阻塞',
      SessionStatus.error => '出错',
      SessionStatus.disconnected => '未连接',
      SessionStatus.unknown => '状态未知',
    };
  }

  SessionSummary copyWith({
    String? title,
    SessionStatus? status,
    bool? takeover,
    bool? unread,
    int? updatedSeq,
  }) {
    return SessionSummary(
      id: id,
      connectorId: connectorId,
      projectId: projectId,
      runtimeId: runtimeId,
      runtimeKind: runtimeKind,
      runtimeName: runtimeName,
      externalSessionId: externalSessionId,
      title: title ?? this.title,
      cwd: cwd,
      status: status ?? this.status,
      takeover: takeover ?? this.takeover,
      connectorStatus: connectorStatus,
      pinned: pinned,
      archived: archived,
      unread: unread ?? this.unread,
      lastReadSeq: lastReadSeq,
      updatedSeq: updatedSeq ?? this.updatedSeq,
      lastActivityAt: lastActivityAt,
      sortAt: sortAt,
      canRename: canRename,
    );
  }
}

class DashboardData {
  const DashboardData({
    required this.connectors,
    required this.projects,
    required this.sessions,
    required this.runtimes,
  });

  factory DashboardData.empty() {
    return const DashboardData(
      connectors: [],
      projects: [],
      sessions: [],
      runtimes: [],
    );
  }

  factory DashboardData.fromSnapshot(Map<String, dynamic> json) {
    return DashboardData(
      connectors: asJsonList(json['connectors'])
          .map(asJsonMap)
          .map(DashboardConnector.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false),
      projects: asJsonList(json['projects'])
          .map(asJsonMap)
          .map(DashboardProject.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false),
      sessions: asJsonList(json['sessions'])
          .map(asJsonMap)
          .map(SessionSummary.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false),
      runtimes: asJsonList(json['runtimes'])
          .map(asJsonMap)
          .map(DashboardRuntime.fromJson)
          .where((item) => item.runtimeId.isNotEmpty)
          .toList(growable: false),
    );
  }

  final List<DashboardConnector> connectors;
  final List<DashboardProject> projects;
  final List<SessionSummary> sessions;
  final List<DashboardRuntime> runtimes;

  DashboardProject? projectById(String? id) {
    if (id == null) return null;
    for (final project in projects) {
      if (project.id == id) return project;
    }
    return null;
  }

  DashboardConnector? connectorById(String id) {
    for (final connector in connectors) {
      if (connector.id == id) return connector;
    }
    return null;
  }
}

enum DeliveryState { sending, sent, failed }

class TimelineEntry {
  const TimelineEntry({
    required this.id,
    required this.sessionId,
    required this.type,
    required this.status,
    required this.role,
    required this.content,
    required this.raw,
    required this.orderSeq,
    required this.revision,
    required this.updatedSeq,
    required this.createdAt,
    required this.updatedAt,
    this.deliveryState,
    this.clientMessageId,
    this.localFailure,
  });

  factory TimelineEntry.fromJson(Map<String, dynamic> json) {
    final source = asJsonMap(json['source']);
    final content = asJsonMap(json['content']);
    final clientMessageId =
        stringValue(source['clientMessageId']) ??
        stringValue(source['client_message_id']) ??
        stringValue(content['clientMessageId']) ??
        stringValue(content['client_message_id']) ??
        stringValue(json['clientMessageId']);
    return TimelineEntry(
      id: stringValue(json['id']) ?? '',
      sessionId: stringValue(json['sessionId']) ?? '',
      type: stringValue(json['type']) ?? 'unknown',
      status: stringValue(json['status']) ?? 'unknown',
      role: stringValue(json['role']),
      content: content,
      raw: json,
      orderSeq: intValue(json['orderSeq']),
      revision: intValue(json['revision'], 1),
      updatedSeq: intValue(json['updatedSeq']),
      createdAt: parseDate(json['createdAt']),
      updatedAt: parseDate(json['updatedAt'] ?? json['createdAt']),
      clientMessageId: clientMessageId,
    );
  }

  factory TimelineEntry.localUserMessage({
    required String sessionId,
    required String clientMessageId,
    required String text,
  }) {
    return TimelineEntry(
      id: 'local-$clientMessageId',
      sessionId: sessionId,
      type: 'message',
      status: 'pending',
      role: 'user',
      content: <String, dynamic>{'text': text},
      raw: const <String, dynamic>{},
      orderSeq: 1 << 52,
      revision: 0,
      updatedSeq: 0,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      deliveryState: DeliveryState.sending,
      clientMessageId: clientMessageId,
    );
  }

  final String id;
  final String sessionId;
  final String type;
  final String status;
  final String? role;
  final Map<String, dynamic> content;
  final Map<String, dynamic> raw;
  final int orderSeq;
  final int revision;
  final int updatedSeq;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DeliveryState? deliveryState;
  final String? clientMessageId;
  final String? localFailure;

  bool get isLocal => deliveryState != null;
  bool get isHidden => status == 'hidden';
  bool get isUser => role == 'user';
  bool get isAssistant => role == 'assistant';
  bool get isReasoning => type == 'reasoning' || content['kind'] == 'reasoning';
  bool get isTurnBoundary => type == 'turn.start' || type == 'turn.end';
  bool get isTool =>
      type == 'tool' ||
      type == 'file_change' ||
      type == 'artifact' ||
      type == 'attachment';

  String? get echoClientMessageId {
    final source = asJsonMap(raw['source']);
    return stringValue(source['clientMessageId']) ??
        stringValue(source['client_message_id']) ??
        stringValue(content['clientMessageId']) ??
        stringValue(content['client_message_id']) ??
        stringValue(raw['clientMessageId']) ??
        clientMessageId;
  }

  String get displayText {
    if (type == 'message') {
      return stringValue(
            content['text'] ?? content['content'] ?? content['message'],
          ) ??
          '';
    }
    if (isReasoning) {
      return stringValue(content['summary'] ?? content['text']) ?? '';
    }
    if (type == 'marker' || type == 'system') {
      return stringValue(content['title'] ?? content['text']) ?? '';
    }
    if (isTool) {
      return stringValue(
            content['name'] ?? content['title'] ?? content['path'],
          ) ??
          (type == 'file_change' ? '文件变更' : '工具调用');
    }
    return stringValue(content['text'] ?? content['title']) ?? '';
  }

  List<TimelineAttachment> get attachments {
    return asJsonList(content['attachments'])
        .map(asJsonMap)
        .map(TimelineAttachment.fromJson)
        .where((item) => item.url != null || item.name.isNotEmpty)
        .toList(growable: false);
  }

  TimelineEntry copyWith({DeliveryState? deliveryState, String? localFailure}) {
    return TimelineEntry(
      id: id,
      sessionId: sessionId,
      type: type,
      status: status,
      role: role,
      content: content,
      raw: raw,
      orderSeq: orderSeq,
      revision: revision,
      updatedSeq: updatedSeq,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deliveryState: deliveryState ?? this.deliveryState,
      clientMessageId: clientMessageId,
      localFailure: localFailure ?? this.localFailure,
    );
  }
}

List<TimelineEntry> reconcileTimelineSnapshot({
  required List<TimelineEntry> serverItems,
  required Iterable<TimelineEntry> localItems,
}) {
  final acknowledged = <String>{
    for (final item in serverItems)
      if (item.echoClientMessageId case final String clientMessageId)
        clientMessageId,
  };
  return <TimelineEntry>[
    ...serverItems,
    for (final local in localItems)
      if (local.clientMessageId == null ||
          !acknowledged.contains(local.clientMessageId))
        local,
  ];
}

class TimelineAttachment {
  const TimelineAttachment({
    required this.name,
    required this.mediaType,
    required this.url,
  });

  factory TimelineAttachment.fromJson(Map<String, dynamic> json) {
    return TimelineAttachment(
      name: stringValue(json['name'] ?? json['fileName']) ?? '',
      mediaType: stringValue(json['mediaType'] ?? json['mimeType']) ?? '',
      url: stringValue(
        json['url'] ?? json['downloadUrl'] ?? json['thumbnailUrl'],
      ),
    );
  }

  final String name;
  final String mediaType;
  final String? url;

  bool get isImage =>
      mediaType.startsWith('image/') ||
      RegExp(
        r'\.(png|jpe?g|gif|webp|heic)$',
        caseSensitive: false,
      ).hasMatch(name);
}

class RuntimeCommand {
  const RuntimeCommand({
    required this.id,
    required this.title,
    required this.description,
    required this.enabled,
    required this.acceptsArgs,
  });

  factory RuntimeCommand.fromJson(Map<String, dynamic> json) {
    return RuntimeCommand(
      id: stringValue(json['id']) ?? '',
      title: stringValue(json['title']) ?? '',
      description: stringValue(json['description']),
      enabled: boolValue(json['enabled'], true),
      acceptsArgs: boolValue(json['acceptsArgs']),
    );
  }

  final String id;
  final String title;
  final String? description;
  final bool enabled;
  final bool acceptsArgs;
}

class RuntimeCapability {
  const RuntimeCapability({
    required this.capabilityId,
    required this.runtime,
    required this.runtimeId,
    required this.supported,
    required this.available,
    required this.allowed,
  });

  factory RuntimeCapability.fromJson(Map<String, dynamic> json) {
    return RuntimeCapability(
      capabilityId: stringValue(json['capabilityId']) ?? '',
      runtime: stringValue(json['runtime']),
      runtimeId: stringValue(json['runtimeId']),
      supported: boolValue(json['supported'], true),
      available: boolValue(json['available'], true),
      allowed: boolValue(json['allowed'], true),
    );
  }

  final String capabilityId;
  final String? runtime;
  final String? runtimeId;
  final bool supported;
  final bool available;
  final bool allowed;

  bool get usable => supported && available && allowed;
}

class CapabilitySet {
  const CapabilitySet({required this.revision, required this.capabilities});

  const CapabilitySet.empty() : revision = 0, capabilities = const [];

  factory CapabilitySet.fromJson(Map<String, dynamic> json) {
    return CapabilitySet(
      revision: intValue(json['revision']),
      capabilities: asJsonList(json['capabilities'])
          .map(asJsonMap)
          .map(RuntimeCapability.fromJson)
          .where((capability) => capability.capabilityId.isNotEmpty)
          .toList(growable: false),
    );
  }

  final int revision;
  final List<RuntimeCapability> capabilities;

  bool allows(String capabilityId, {String? runtimeId, String? runtimeType}) {
    final capability = find(
      capabilityId,
      runtimeId: runtimeId,
      runtimeType: runtimeType,
    );
    return capability?.usable ?? false;
  }

  RuntimeCapability? find(
    String capabilityId, {
    String? runtimeId,
    String? runtimeType,
  }) {
    final matches = capabilities
        .where((capability) => capability.capabilityId == capabilityId)
        .toList(growable: false);
    if (matches.isEmpty) return null;
    if (runtimeId != null && runtimeId.isNotEmpty) {
      for (final capability in matches) {
        if (capability.runtimeId == runtimeId) return capability;
      }
    }
    if (runtimeType != null && runtimeType.isNotEmpty) {
      for (final capability in matches) {
        if (capability.runtime == runtimeType) return capability;
      }
    }
    for (final capability in matches) {
      if ((capability.runtimeId?.isEmpty ?? true) &&
          (capability.runtime?.isEmpty ?? true)) {
        return capability;
      }
    }
    return null;
  }
}

class SessionSnapshot {
  const SessionSnapshot({
    required this.session,
    required this.status,
    required this.items,
    required this.commands,
    required this.capabilities,
  });

  final SessionSummary session;
  final SessionStatus status;
  final List<TimelineEntry> items;
  final List<RuntimeCommand> commands;
  final CapabilitySet capabilities;
}

class DashboardSocketMessage {
  const DashboardSocketMessage({required this.data, required this.isSnapshot});

  final Map<String, dynamic> data;
  final bool isSnapshot;
}

class SocketTicket {
  const SocketTicket({required this.ticket, required this.expiresAt});

  factory SocketTicket.fromJson(Map<String, dynamic> json) {
    return SocketTicket(
      ticket: stringValue(json['ticket']) ?? '',
      expiresAt: parseDate(json['expiresAt']),
    );
  }

  final String ticket;
  final DateTime? expiresAt;
}

class SessionSocketEvent {
  const SessionSocketEvent({
    required this.type,
    required this.sequence,
    required this.payload,
    required this.raw,
  });

  factory SessionSocketEvent.fromJson(Map<String, dynamic> json) {
    return SessionSocketEvent(
      type: stringValue(json['type']) ?? '',
      sequence: intValue(json['sequence']),
      payload: asJsonMap(json['payload']),
      raw: json,
    );
  }

  final String type;
  final int sequence;
  final Map<String, dynamic> payload;
  final Map<String, dynamic> raw;
}

class AppException implements Exception {
  const AppException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class DebouncedValue<T> {
  DebouncedValue(this.value);

  T value;
  Timer? _timer;

  void run(Duration delay, void Function() callback) {
    _timer?.cancel();
    _timer = Timer(delay, callback);
  }

  void dispose() {
    _timer?.cancel();
  }
}
