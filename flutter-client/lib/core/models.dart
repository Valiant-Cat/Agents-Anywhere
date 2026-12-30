import 'dart:async';

import 'config.dart';

Map<String, dynamic> asJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, value) => MapEntry(key.toString(), value));
  }
  return const <String, dynamic>{};
}

Map<String, dynamic>? _nullableJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, value) => MapEntry(key.toString(), value));
  }
  return null;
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
    this.emailVerified = false,
    required this.role,
    this.avatar,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: stringValue(json['userId'] ?? json['id']) ?? '',
      displayName: stringValue(json['displayName']) ?? '',
      email: stringValue(json['email']),
      emailVerified: boolValue(json['emailVerified']),
      role: stringValue(json['role']) ?? 'member',
      avatar: stringValue(json['avatar']),
    );
  }

  final String id;
  final String displayName;
  final String? email;
  final bool emailVerified;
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

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'userId': id,
      'displayName': displayName,
      'email': email,
      'emailVerified': emailVerified,
      'role': role,
      'avatar': avatar,
    };
  }

  UserProfile copyWith({
    String? displayName,
    String? email,
    bool clearEmail = false,
    bool? emailVerified,
    String? role,
    String? avatar,
    bool clearAvatar = false,
  }) {
    return UserProfile(
      id: id,
      displayName: displayName ?? this.displayName,
      email: clearEmail ? null : email ?? this.email,
      emailVerified: emailVerified ?? this.emailVerified,
      role: role ?? this.role,
      avatar: clearAvatar ? null : avatar ?? this.avatar,
    );
  }
}

class PublicAnnouncement {
  const PublicAnnouncement({required this.markdown, required this.publishedAt});

  factory PublicAnnouncement.fromJson(Map<String, dynamic> json) {
    return PublicAnnouncement(
      markdown: stringValue(json['markdown']) ?? '',
      publishedAt: stringValue(json['publishedAt']) ?? '',
    );
  }

  final String markdown;
  final String publishedAt;

  DateTime? get publishedDate => DateTime.tryParse(publishedAt)?.toUtc();

  bool get isDisplayable => markdown.trim().isNotEmpty && publishedDate != null;
}

class AuthConfig {
  const AuthConfig({
    required this.emailVerificationRequired,
    required this.needsBootstrap,
    required this.registrationOpen,
    required this.oauthRegistrationOpen,
    required this.oauthEnabled,
    required this.oauthExchangeEnabled,
    required this.passwordResetEnabled,
    required this.oauthProviderLabel,
    required this.setupTokenExpiresAt,
  });

  factory AuthConfig.fromJson(Map<String, dynamic> json) {
    return AuthConfig(
      emailVerificationRequired: boolValue(json['emailVerificationRequired']),
      needsBootstrap: boolValue(json['needsBootstrap']),
      registrationOpen: boolValue(json['registrationOpen']),
      oauthRegistrationOpen: boolValue(json['oauthRegistrationOpen']),
      oauthEnabled: boolValue(json['oauthEnabled']),
      oauthExchangeEnabled: boolValue(json['oauthExchangeEnabled']),
      passwordResetEnabled: boolValue(json['passwordResetEnabled']),
      oauthProviderLabel: stringValue(json['oauthProviderLabel']),
      setupTokenExpiresAt: stringValue(json['setupTokenExpiresAt']),
    );
  }

  final bool emailVerificationRequired;
  final bool needsBootstrap;
  final bool registrationOpen;
  final bool oauthRegistrationOpen;
  final bool oauthEnabled;
  final bool oauthExchangeEnabled;
  final bool passwordResetEnabled;
  final String? oauthProviderLabel;
  final String? setupTokenExpiresAt;
}

class EmailCodeResult {
  const EmailCodeResult({required this.expiresIn, required this.retryAfter});

  factory EmailCodeResult.fromJson(Map<String, dynamic> json) {
    return EmailCodeResult(
      expiresIn: intValue(json['expiresIn'], 600),
      retryAfter: intValue(json['retryAfter'], 60),
    );
  }

  final int expiresIn;
  final int retryAfter;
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

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'connectorKind': kind,
      'status': status.name,
      'deviceOs': deviceOs,
      'lastSeenAt': lastSeenAt?.toUtc().toIso8601String(),
    };
  }

  DashboardConnector copyWith({String? name, RuntimePresence? status}) {
    return DashboardConnector(
      id: id,
      name: name ?? this.name,
      kind: kind,
      status: status ?? this.status,
      deviceOs: deviceOs,
      lastSeenAt: lastSeenAt,
    );
  }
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

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'connectorId': connectorId,
      'name': name,
      'workspacePath': workspacePath,
      'pinned': pinned,
      'sidebarSessionCounts': <String, dynamic>{
        'active': activeSessionCount,
        'archived': archivedSessionCount,
      },
      'lastActivityAt': lastActivityAt?.toUtc().toIso8601String(),
    };
  }

  DashboardProject copyWith({
    String? name,
    String? workspacePath,
    bool? pinned,
    int? activeSessionCount,
    int? archivedSessionCount,
    DateTime? lastActivityAt,
  }) {
    return DashboardProject(
      id: id,
      connectorId: connectorId,
      name: name ?? this.name,
      workspacePath: workspacePath ?? this.workspacePath,
      pinned: pinned ?? this.pinned,
      activeSessionCount: activeSessionCount ?? this.activeSessionCount,
      archivedSessionCount: archivedSessionCount ?? this.archivedSessionCount,
      lastActivityAt: lastActivityAt ?? this.lastActivityAt,
    );
  }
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
    this.present = true,
    this.available = true,
    this.reason,
    this.maturity,
    this.modelConnection,
    this.managedBy,
    this.schema,
    this.uiSchema = const <String, dynamic>{},
    this.defaults = const <String, dynamic>{},
    this.config,
    this.secretFields = const <String, RuntimeSecretField>{},
    this.error,
    this.phase,
    this.metadata = const <String, dynamic>{},
    this.lastDiscoveredAt,
    this.createdAt,
    this.updatedAt,
  });

  factory DashboardRuntime.fromJson(Map<String, dynamic> json) {
    final descriptor = _nullableJsonMap(json['configSchema']);
    final schema = descriptor?['schema'] ?? json['schema'];
    final uiSchema = descriptor?['uiSchema'] ?? json['uiSchema'];
    final defaults = descriptor?['defaults'] ?? json['defaults'];
    final rawSecretFields = asJsonMap(json['secretFields']);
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
      present: boolValue(json['present'], true),
      available: boolValue(json['available'], true),
      reason: stringValue(json['reason']),
      maturity: stringValue(json['maturity']),
      modelConnection: asJsonMap(json['modelConnection']).isEmpty
          ? null
          : asJsonMap(json['modelConnection']),
      managedBy: stringValue(json['managedBy']),
      schema: schema is Map ? Map<String, dynamic>.from(schema) : null,
      uiSchema: uiSchema is Map
          ? Map<String, dynamic>.from(uiSchema)
          : const <String, dynamic>{},
      defaults: defaults is Map
          ? Map<String, dynamic>.from(defaults)
          : const <String, dynamic>{},
      config: json['config'],
      secretFields: <String, RuntimeSecretField>{
        for (final entry in rawSecretFields.entries)
          if (entry.value is Map)
            entry.key: RuntimeSecretField.fromJson(entry.value),
      },
      error: _nullableJsonMap(json['error']),
      phase: json['phase'],
      metadata: _nullableJsonMap(json['metadata']) ?? const <String, dynamic>{},
      lastDiscoveredAt: stringValue(json['lastDiscoveredAt']),
      createdAt: stringValue(json['createdAt']),
      updatedAt: stringValue(json['updatedAt']),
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
  final bool present;
  final bool available;
  final String? reason;
  final String? maturity;
  final Map<String, dynamic>? modelConnection;
  final String? managedBy;
  final Map<String, dynamic>? schema;
  final Map<String, dynamic> uiSchema;
  final Map<String, dynamic> defaults;
  final Object? config;
  final Map<String, RuntimeSecretField> secretFields;
  final Map<String, dynamic>? error;
  final Object? phase;
  final Map<String, dynamic> metadata;
  final String? lastDiscoveredAt;
  final String? createdAt;
  final String? updatedAt;

  String? get badgeMaturity =>
      stringValue(modelConnection?['maturity']) ?? maturity;

  String? get modelConnectionScope => stringValue(modelConnection?['scope']);

  String get sessionDisplayName =>
      displayName.trim().isNotEmpty ? displayName.trim() : typeDisplayName;

  bool get usable =>
      configured &&
      active &&
      !const {'stopped', 'unavailable', 'error'}.contains(transportStatus);

  String get statusLabel {
    if (configured && !active) return '未启动';
    return switch (transportStatus) {
      'stopped' => '已停止',
      'discovering' => '正在发现',
      'available' => '可用',
      'unavailable' => '不可用',
      'validating' => '正在验证',
      'starting' => '启动中',
      'running' => '运行中',
      'stopping' => '停止中',
      'error' => '错误',
      _ => '未知',
    };
  }

  String? get errorMessage {
    final value = error;
    if (value == null || value.isEmpty) return null;
    return stringValue(value['message']) ?? stringValue(value['code']);
  }
}

class RuntimeSecretField {
  const RuntimeSecretField({required this.isSet, this.hint});

  factory RuntimeSecretField.fromJson(Object? raw) {
    final json = asJsonMap(raw);
    return RuntimeSecretField(
      isSet: boolValue(json['set']),
      hint: stringValue(json['hint']),
    );
  }

  final bool isSet;
  final String? hint;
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

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'connectorId': connectorId,
      'projectId': projectId,
      'runtimeId': runtimeId,
      'runtimeType': runtimeKind,
      'runtimeName': runtimeName,
      'externalSessionId': externalSessionId,
      'title': title,
      'cwd': cwd,
      'status': status.name,
      'takeover': takeover,
      'connectorStatus': connectorStatus.name,
      'pinned': pinned,
      'archived': archived,
      'unread': unread,
      'lastReadSeq': lastReadSeq,
      'updatedSeq': updatedSeq,
      'lastActivityAt': lastActivityAt?.toUtc().toIso8601String(),
      'sortAt': sortAt?.toUtc().toIso8601String(),
      'canRename': canRename,
    };
  }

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
    bool? pinned,
    bool? archived,
    bool? unread,
    int? updatedSeq,
    bool? canRename,
    String? projectId,
    bool clearProjectId = false,
  }) {
    return SessionSummary(
      id: id,
      connectorId: connectorId,
      projectId: clearProjectId ? null : projectId ?? this.projectId,
      runtimeId: runtimeId,
      runtimeKind: runtimeKind,
      runtimeName: runtimeName,
      externalSessionId: externalSessionId,
      title: title ?? this.title,
      cwd: cwd,
      status: status ?? this.status,
      takeover: takeover ?? this.takeover,
      connectorStatus: connectorStatus,
      pinned: pinned ?? this.pinned,
      archived: archived ?? this.archived,
      unread: unread ?? this.unread,
      lastReadSeq: lastReadSeq,
      updatedSeq: updatedSeq ?? this.updatedSeq,
      lastActivityAt: lastActivityAt,
      sortAt: sortAt,
      canRename: canRename ?? this.canRename,
    );
  }
}

class ConnectorCredential {
  const ConnectorCredential({
    required this.connector,
    required this.connectorToken,
    required this.tokenPrefix,
  });

  factory ConnectorCredential.fromJson(Map<String, dynamic> json) {
    return ConnectorCredential(
      connector: DashboardConnector.fromJson(asJsonMap(json['connector'])),
      connectorToken: stringValue(json['connectorToken']) ?? '',
      tokenPrefix: stringValue(json['tokenPrefix']) ?? '',
    );
  }

  final DashboardConnector connector;
  final String connectorToken;
  final String tokenPrefix;

  ConnectorCredential copyWith({DashboardConnector? connector}) {
    return ConnectorCredential(
      connector: connector ?? this.connector,
      connectorToken: connectorToken,
      tokenPrefix: tokenPrefix,
    );
  }
}

class PairingClaimResult {
  const PairingClaimResult({required this.status, required this.connector});

  factory PairingClaimResult.fromJson(Map<String, dynamic> json) {
    final connectorJson = asJsonMap(json['connector']);
    return PairingClaimResult(
      status: stringValue(json['status']) ?? '',
      connector: connectorJson.isEmpty
          ? null
          : DashboardConnector.fromJson(connectorJson),
    );
  }

  final String status;
  final DashboardConnector? connector;

  bool get claimed => status == 'claimed' && connector != null;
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

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'connectors': connectors.map((item) => item.toJson()).toList(),
      'projects': projects.map((item) => item.toJson()).toList(),
      'sessions': sessions.map((item) => item.toJson()).toList(),
    };
  }

  DashboardData copyWith({
    List<DashboardConnector>? connectors,
    List<DashboardProject>? projects,
    List<SessionSummary>? sessions,
    List<DashboardRuntime>? runtimes,
  }) {
    return DashboardData(
      connectors: connectors ?? this.connectors,
      projects: projects ?? this.projects,
      sessions: sessions ?? this.sessions,
      runtimes: runtimes ?? this.runtimes,
    );
  }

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

enum DeliveryState { sending, accepted, uncertain, sent, failed }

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
    List<TimelineAttachment> attachments = const <TimelineAttachment>[],
  }) {
    return TimelineEntry(
      id: 'local-$clientMessageId',
      sessionId: sessionId,
      type: 'message',
      status: 'pending',
      role: 'user',
      content: <String, dynamic>{
        'text': text,
        if (attachments.isNotEmpty)
          'attachments': attachments
              .map(
                (item) => <String, dynamic>{
                  'fileId': item.fileId,
                  'name': item.name,
                  'mediaType': item.mediaType,
                  'url': item.url,
                  'thumbnailUrl': item.thumbnailUrl,
                  'size': item.size,
                },
              )
              .toList(growable: false),
      },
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

  DeliveryState? get effectiveDeliveryState {
    if (!isUser && !isLocal) return null;
    if (deliveryState != null) return deliveryState;
    return switch (status.toLowerCase()) {
      'failed' || 'error' || 'rejected' => DeliveryState.failed,
      'accepted' => DeliveryState.accepted,
      'queued' => DeliveryState.sent,
      'uncertain' => DeliveryState.uncertain,
      'pending' || 'sending' => DeliveryState.sending,
      _ => DeliveryState.sent,
    };
  }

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
        .map((item) => TimelineAttachment.fromJson(item, sessionId: sessionId))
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

  TimelineEntry withContentAttachments(List<TimelineAttachment> attachments) {
    return TimelineEntry(
      id: id,
      sessionId: sessionId,
      type: type,
      status: status,
      role: role,
      content: <String, dynamic>{
        ...content,
        if (attachments.isNotEmpty)
          'attachments': attachments
              .map(
                (item) => <String, dynamic>{
                  'fileId': item.fileId,
                  'name': item.name,
                  'mediaType': item.mediaType,
                  'url': item.url,
                  'thumbnailUrl': item.thumbnailUrl,
                  'size': item.size,
                },
              )
              .toList(growable: false),
      },
      raw: raw,
      orderSeq: orderSeq,
      revision: revision,
      updatedSeq: updatedSeq,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deliveryState: deliveryState,
      clientMessageId: clientMessageId,
      localFailure: localFailure,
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
    this.fileId,
    this.thumbnailUrl,
    this.size,
    this.localBytes,
  });

  factory TimelineAttachment.fromJson(
    Map<String, dynamic> json, {
    String? sessionId,
  }) {
    final fileId = stringValue(json['fileId'] ?? json['id']);
    final explicitUrl = stringValue(
      json['url'] ?? json['downloadUrl'] ?? json['thumbnailUrl'],
    );
    return TimelineAttachment(
      name: stringValue(json['name'] ?? json['fileName']) ?? '',
      mediaType: stringValue(json['mediaType'] ?? json['mimeType']) ?? '',
      url:
          explicitUrl ??
          (sessionId != null && fileId != null && fileId.isNotEmpty
              ? '/api/v2/sessions/${Uri.encodeComponent(sessionId)}/attachments/${Uri.encodeComponent(fileId)}'
              : null),
      fileId: fileId,
      thumbnailUrl: stringValue(json['thumbnailUrl']),
      size: json['size'] is num ? (json['size'] as num).toInt() : null,
    );
  }

  final String name;
  final String mediaType;
  final String? url;
  final String? fileId;
  final String? thumbnailUrl;
  final int? size;
  final List<int>? localBytes;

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

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'description': description,
      'enabled': enabled,
      'acceptsArgs': acceptsArgs,
    };
  }
}

class RuntimeCatalogOption {
  const RuntimeCatalogOption({
    required this.id,
    required this.title,
    required this.detail,
    required this.selectionId,
    required this.enabled,
    required this.isDefault,
    required this.selected,
    required this.disabledReason,
  });

  factory RuntimeCatalogOption.fromJson(Map<String, dynamic> json) {
    return RuntimeCatalogOption(
      id: stringValue(json['id']) ?? '',
      title:
          stringValue(json['displayName']) ??
          stringValue(json['title']) ??
          stringValue(json['name']) ??
          stringValue(json['id']) ??
          '',
      detail:
          stringValue(json['description']) ??
          stringValue(json['subtitle']) ??
          '',
      selectionId: stringValue(json['selectionId'] ?? json['selectionID']),
      enabled: boolValue(json['enabled'], true),
      isDefault: boolValue(json['default']),
      selected: boolValue(json['selected']),
      disabledReason: stringValue(json['disabledReason']),
    );
  }

  final String id;
  final String title;
  final String detail;
  final String? selectionId;
  final bool enabled;
  final bool isDefault;
  final bool selected;
  final String? disabledReason;
}

class RuntimeModelOption {
  const RuntimeModelOption({required this.option, required this.reasoning});

  factory RuntimeModelOption.fromJson(Map<String, dynamic> json) {
    return RuntimeModelOption(
      option: RuntimeCatalogOption.fromJson(<String, dynamic>{
        ...json,
        if (json['displayName'] == null) 'displayName': json['id'],
      }),
      reasoning: asJsonList(json['reasoningItems'] ?? json['reasoning'])
          .map(asJsonMap)
          .map(RuntimeCatalogOption.fromJson)
          .toList(growable: false),
    );
  }

  final RuntimeCatalogOption option;
  final List<RuntimeCatalogOption> reasoning;
}

class RuntimeSettingsCatalog {
  const RuntimeSettingsCatalog({
    required this.models,
    required this.permissions,
  });

  factory RuntimeSettingsCatalog.fromJson({
    required Map<String, dynamic> modelJson,
    required Map<String, dynamic> permissionJson,
  }) {
    final modelCatalog = asJsonMap(modelJson['catalog'] ?? modelJson);
    final permissionCatalog = asJsonMap(
      permissionJson['catalog'] ?? permissionJson,
    );
    return RuntimeSettingsCatalog(
      models: asJsonList(
        modelCatalog['models'] ?? modelJson['models'],
      ).map(asJsonMap).map(RuntimeModelOption.fromJson).toList(growable: false),
      permissions:
          asJsonList(
                permissionCatalog['permissions'] ??
                    permissionJson['permissions'],
              )
              .map(asJsonMap)
              .map(RuntimeCatalogOption.fromJson)
              .toList(growable: false),
    );
  }

  final List<RuntimeModelOption> models;
  final List<RuntimeCatalogOption> permissions;
}

class RuntimeCapability {
  const RuntimeCapability({
    required this.capabilityId,
    required this.runtime,
    required this.runtimeId,
    required this.supported,
    required this.available,
    required this.allowed,
    this.unavailableReason,
    this.metadata = const <String, dynamic>{},
  });

  factory RuntimeCapability.fromJson(Map<String, dynamic> json) {
    return RuntimeCapability(
      capabilityId: stringValue(json['capabilityId']) ?? '',
      runtime: stringValue(json['runtime']),
      runtimeId: stringValue(json['runtimeId']),
      supported: boolValue(json['supported'], true),
      available: boolValue(json['available'], true),
      allowed: boolValue(json['allowed'], true),
      unavailableReason: stringValue(json['unavailableReason']),
      metadata: asJsonMap(json['metadata']),
    );
  }

  final String capabilityId;
  final String? runtime;
  final String? runtimeId;
  final bool supported;
  final bool available;
  final bool allowed;
  final String? unavailableReason;
  final Map<String, dynamic> metadata;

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
    this.hasOlder = false,
    this.nextSeq = 0,
    this.raw = const <String, dynamic>{},
  });

  final SessionSummary session;
  final SessionStatus status;
  final List<TimelineEntry> items;
  final List<RuntimeCommand> commands;
  final CapabilitySet capabilities;
  final bool hasOlder;
  final int nextSeq;
  final Map<String, dynamic> raw;
}

class TimelinePage {
  const TimelinePage({
    required this.items,
    required this.hasMore,
    required this.nextSeq,
  });

  final List<TimelineEntry> items;
  final bool hasMore;
  final int nextSeq;
}

class MobileLoginPayload {
  const MobileLoginPayload({
    required this.userId,
    required this.loginToken,
    required this.webUrl,
  });

  factory MobileLoginPayload.fromJson(Map<String, dynamic> json) {
    return MobileLoginPayload(
      userId: stringValue(json['userId']) ?? '',
      loginToken: stringValue(json['loginToken']) ?? '',
      webUrl:
          stringValue(json['webUrl'] ?? json['serverUrl']) ??
          AppConfig.defaultServerUrl,
    );
  }

  final String userId;
  final String loginToken;
  final String webUrl;

  bool get isValid =>
      userId.trim().isNotEmpty &&
      loginToken.trim().isNotEmpty &&
      webUrl.trim().isNotEmpty;
}

class ComposerAttachmentDraft {
  const ComposerAttachmentDraft({
    required this.id,
    required this.name,
    required this.mediaType,
    required this.bytes,
    this.previewBytes,
  });

  final String id;
  final String name;
  final String mediaType;
  final List<int> bytes;
  final List<int>? previewBytes;

  bool get isImage => mediaType.startsWith('image/');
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
  const AppException(this.message, {this.statusCode, this.serverCode});

  final String message;
  final int? statusCode;
  final String? serverCode;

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
