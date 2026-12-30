import 'dart:convert';

import '../../core/models.dart';
import '../../core/session_extensions.dart';

enum TimelinePresentationKind { tool, reasoning, artifact, compact, marker }

enum TimelineFileChangeAction { add, modify, delete, rename, unknown }

class TimelineFileChange {
  TimelineFileChange({
    required this.raw,
    required this.index,
    required this.cwd,
  }) : path = timelinePath(raw),
       displayPath = timelineDisplayPath(timelinePath(raw) ?? '', cwd),
       action = _parseAction(raw),
       code = _normalizedCode(raw),
       diff = _normalizedDiff(raw, _parseAction(raw), _normalizedCode(raw));

  final int index;
  final Map<String, dynamic> raw;
  final String? cwd;
  final String? path;
  final String displayPath;
  final TimelineFileChangeAction action;
  final String? code;
  final String? diff;

  String get id => '$index:${path ?? ''}';

  String get actionLabel {
    return switch (action) {
      TimelineFileChangeAction.add => '新增',
      TimelineFileChangeAction.modify => '修改',
      TimelineFileChangeAction.delete => '删除',
      TimelineFileChangeAction.rename => '重命名',
      TimelineFileChangeAction.unknown => '变更',
    };
  }

  static List<Map<String, dynamic>> rawChanges(
    Map<String, dynamic> raw, {
    bool allowDirect = true,
  }) {
    final changes = raw['changes'];
    if (changes is List && changes.isNotEmpty) {
      return changes.map(asJsonMap).toList(growable: false);
    }
    if (changes is Map && changes.isNotEmpty) {
      final keys = changes.keys.map((key) => key.toString()).toList()..sort();
      return <Map<String, dynamic>>[
        for (final key in keys)
          if (changes[key] is Map)
            <String, dynamic>{
              'path': key,
              ...asJsonMap(changes[key]),
              if (asJsonMap(changes[key])['path'] == null) 'path': key,
            },
      ];
    }
    if (allowDirect && timelinePath(raw) != null) {
      return <Map<String, dynamic>>[raw];
    }
    return const <Map<String, dynamic>>[];
  }

  static TimelineFileChangeAction _parseAction(Map<String, dynamic> raw) {
    final kind = raw['kind'];
    final value =
        firstTimelineString(<Object?>[
          kind is Map ? asJsonMap(kind)['type'] : null,
          raw['action'],
          raw['type'],
          raw['status'],
          raw['kind'],
        ])?.toLowerCase() ??
        '';
    return switch (value) {
      'add' || 'added' || 'create' || 'created' => TimelineFileChangeAction.add,
      'delete' ||
      'deleted' ||
      'remove' ||
      'removed' => TimelineFileChangeAction.delete,
      'rename' ||
      'renamed' ||
      'move' ||
      'moved' => TimelineFileChangeAction.rename,
      'modify' ||
      'modified' ||
      'change' ||
      'changed' ||
      'edit' ||
      'edited' ||
      'update' ||
      'updated' => TimelineFileChangeAction.modify,
      _ => TimelineFileChangeAction.unknown,
    };
  }

  static String? _normalizedCode(Map<String, dynamic> raw) {
    final value = firstTimelineString(<Object?>[
      raw['diff'],
      raw['patch'],
      raw['content'],
    ]);
    return value?.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  static String? _normalizedDiff(
    Map<String, dynamic> raw,
    TimelineFileChangeAction action,
    String? code,
  ) {
    if (code == null) return null;
    if (TimelineDiff.isUnified(code)) return code;
    if (action != TimelineFileChangeAction.add &&
        action != TimelineFileChangeAction.delete) {
      return null;
    }
    final sign = action == TimelineFileChangeAction.add ? '+' : '-';
    var lines = code.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) {
      lines = lines.sublist(0, lines.length - 1);
    }
    return lines.map((line) => '$sign$line').join('\n');
  }
}

class TimelinePresentation {
  TimelinePresentation({
    required Map<String, dynamic> content,
    required TimelineEntry entry,
    required this.cwd,
  }) : raw = content {
    final wireKind =
        stringValue(content['kind']) ??
        (entry.type == 'file_change' ? 'file_change' : entry.type);
    final toolInput = content['input'];
    command =
        timelineCommand(content['command']) ??
        (toolInput is Map
            ? timelineCommand(toolInput['command'] ?? toolInput['cmd'])
            : null);
    final parsedChanges = TimelineFileChange.rawChanges(
      content,
      allowDirect: wireKind == 'file_change',
    );
    if (parsedChanges.isEmpty &&
        wireKind == 'file_change' &&
        timelinePath(content) != null) {
      rawChanges = <Map<String, dynamic>>[content];
    } else {
      rawChanges = parsedChanges;
    }
    input = command == null && rawChanges.isEmpty ? toolInput : null;
    filePath = timelinePath(content);
    final external = firstTimelineString(<Object?>[
      content['url'],
      content['openUrl'],
    ]);
    final uri = external == null ? null : Uri.tryParse(external);
    externalURL =
        uri != null &&
            const <String>{'http', 'https'}.contains(uri.scheme.toLowerCase())
        ? uri
        : null;
    if (stringValue(content['code']) == 'model_request_retry') {
      kind = TimelinePresentationKind.marker;
      symbol = 'clock';
      detail = null;
      title = _retryTitle(content);
    } else if (entry.isReasoning) {
      kind = TimelinePresentationKind.reasoning;
      symbol = 'sparkles';
      final reasoning = timelineReasoningText(content);
      final summary = timelineInlineSummary(reasoning);
      title = summary != null && summary.isNotEmpty
          ? '思考：$summary'
          : _isActive(entry.status)
          ? '正在思考'
          : '思考过程';
      detail = null;
    } else if (wireKind == 'compact' &&
        const <String>{'system', 'marker'}.contains(entry.type)) {
      kind = TimelinePresentationKind.compact;
      symbol = 'line.3.horizontal.decrease';
      final state = stringValue(content['state']) ?? '';
      final active =
          const <String>{'started', 'running', 'inProgress'}.contains(state) ||
          _isActive(entry.status);
      title = entry.status == 'failed' || state == 'failed'
          ? '上下文压缩失败'
          : active
          ? '正在压缩上下文'
          : '上下文已压缩';
      detail = entry.status == 'failed' ? content : null;
    } else if (entry.type == 'tool' ||
        wireKind == 'file_change' ||
        entry.type == 'file_change') {
      kind = TimelinePresentationKind.tool;
      symbol = switch (wireKind) {
        'command' => 'terminal',
        'file_change' => 'doc.badge.gearshape',
        'agent_call' => 'person.2',
        'web_search' => 'magnifyingglass',
        'mcp' => 'puzzlepiece.extension',
        _ => 'hammer',
      };
      final inputMap = toolInput is Map ? asJsonMap(toolInput) : null;
      final targetPath =
          filePath ??
          (inputMap == null
              ? null
              : firstTimelineString(<Object?>[
                  inputMap['file_path'],
                  inputMap['notebook_path'],
                  inputMap['path'],
                ]));
      final target = targetPath == null
          ? firstTimelineString(<Object?>[
              content['query'],
              inputMap?['query'],
              content['url'],
              inputMap?['url'],
            ])
          : timelineDisplayPath(targetPath, cwd);
      if (wireKind == 'file_change') {
        final added =
            rawChanges.isNotEmpty &&
            rawChanges.every(
              (rawChange) =>
                  TimelineFileChange(
                    raw: rawChange,
                    index: 0,
                    cwd: cwd,
                  ).action ==
                  TimelineFileChangeAction.add,
            );
        final path = rawChanges.length == 1
            ? timelineDisplayPath(timelinePath(rawChanges.first) ?? '', cwd)
            : null;
        final display = path != null && path.length <= 60 && path.isNotEmpty
            ? path
            : '文件';
        title = added ? 'Created $display' : 'Modified $display';
      } else if (wireKind == 'command') {
        title = '执行 ${command ?? '命令'}';
      } else if (wireKind == 'web_search') {
        title =
            '搜索 ${firstTimelineString(<Object?>[content['query'], inputMap?['query']]) ?? '网页'}';
      } else if (wireKind == 'mcp') {
        title =
            '${firstTimelineString(<Object?>[content['server'], inputMap?['server']]) ?? 'MCP'}'
            ' / '
            '${firstTimelineString(<Object?>[content['tool'], inputMap?['tool']]) ?? '工具'}';
      } else if (wireKind == 'agent_call') {
        final action = switch (stringValue(content['action'])) {
          'invoke' => '调用 Agent',
          'spawn' => '创建 Agent',
          'send_input' => '向 Agent 发送消息',
          'resume' => '恢复 Agent',
          'wait' => '等待 Agent',
          'close' => '结束 Agent',
          _ => 'Agent 调用',
        };
        final description = firstTimelineString(<Object?>[
          content['description'],
          content['title'],
        ]);
        title = description == null || description.isEmpty
            ? action
            : '$action: $description';
      } else {
        final label = firstTimelineString(<Object?>[
          content['toolName'],
          content['name'],
          content['tool'],
          content['title'],
        ]);
        title = <String?>[
          label,
          target,
        ].where((part) => part != null && part.isNotEmpty).join(' ');
        if (title.isEmpty) title = wireKind;
      }
      detail = null;
    } else if (entry.type == 'artifact') {
      kind = TimelinePresentationKind.artifact;
      symbol = 'doc.richtext';
      title = filePath == null
          ? firstTimelineString(<Object?>[content['title'], content['name']]) ??
                wireKind
          : timelineDisplayPath(filePath!, cwd);
      detail = content;
    } else {
      kind = TimelinePresentationKind.marker;
      symbol = _isFailure(entry.status) || wireKind == 'error'
          ? 'exclamationmark.circle'
          : 'clock';
      final message = entry.type == 'marker'
          ? firstTimelineString(<Object?>[content['label'], content['title']])
          : firstTimelineString(<Object?>[
              content['text'],
              content['message'],
              content['rawText'],
              content['details'] is Map
                  ? asJsonMap(content['details'])['error'] is Map
                        ? asJsonMap(
                            asJsonMap(content['details'])['error'],
                          )['message']
                        : null
                  : null,
            ]);
      title =
          message ??
          firstTimelineString(<Object?>[content['title']]) ??
          wireKind;
      final fields = Map<String, dynamic>.from(content);
      for (final key in const <String>[
        'kind',
        'text',
        'message',
        'rawText',
        'label',
        'title',
      ]) {
        fields.remove(key);
      }
      detail = fields.isEmpty ? null : fields;
    }
  }

  final Map<String, dynamic> raw;
  final String? cwd;
  late final TimelinePresentationKind kind;
  late final String title;
  late final String symbol;
  late final String? command;
  late final Object? input;
  late final List<Map<String, dynamic>> rawChanges;
  late final String? filePath;
  late final Uri? externalURL;
  late final Map<String, dynamic>? detail;

  List<TimelineFileChange> get changes {
    return rawChanges
        .asMap()
        .entries
        .map(
          (entry) =>
              TimelineFileChange(raw: entry.value, index: entry.key, cwd: cwd),
        )
        .toList(growable: false);
  }

  String? get output {
    if (rawChanges.isNotEmpty) return null;
    final explicit = firstTimelineString(<Object?>[
      raw['output'],
      raw['outputPreview'],
      raw['outputText'],
      raw['error'],
    ]);
    if (explicit != null) return explicit;
    final value = raw['output'];
    if (value == null) return null;
    return _formatJson(value);
  }

  String? get inputText {
    final value = input;
    if (value == null) return null;
    if (value is Map && value.isEmpty) return null;
    return _formatJson(value);
  }

  String? get detailText {
    final value = detail;
    return value == null || value.isEmpty ? null : _formatJson(value);
  }

  bool get hasToolDetails {
    return command != null ||
        rawChanges.isNotEmpty ||
        inputText != null ||
        output != null;
  }

  static String _retryTitle(Map<String, dynamic> raw) {
    final state = stringValue(raw['state']);
    if (state == 'completed') return '重试结束，模型已恢复响应。';
    if (state == 'interrupted') return '已取消模型请求重试。';
    if (state == 'failed') return '模型请求重试后仍失败。';
    final reason = stringValue(raw['reason']) == 'rate_limit'
        ? '模型服务暂时繁忙，正在重试。'
        : '模型服务暂时不可用，正在重试。';
    final attempt = intValue(raw['attempt'], 1);
    final maxAttempts = raw['maxAttempts'] == null
        ? null
        : intValue(raw['maxAttempts']);
    final progress = maxAttempts == null
        ? '第 $attempt 次重试。'
        : '第 $attempt/$maxAttempts 次重试。';
    final retryInMs = raw['retryInMs'] == null
        ? null
        : intValue(raw['retryInMs']);
    final delay = retryInMs == null
        ? null
        : '本次等待 ${(retryInMs / 1000).ceil()} 秒后重试。';
    return <String?>[reason, progress, delay].whereType<String>().join(' ');
  }

  static String _formatJson(Object value) {
    if (value is String) return value;
    try {
      return const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      return value.toString();
    }
  }

  static bool _isActive(String status) {
    return const <String>{
      'pending',
      'running',
      'waitingApproval',
      'waiting_approval',
      'accepted',
    }.contains(status);
  }

  static bool _isFailure(String status) {
    return const <String>{
      'failed',
      'cancelled',
      'interrupted',
      'error',
    }.contains(status);
  }
}

String? firstTimelineString(List<Object?> values) {
  for (final value in values) {
    final text = stringValue(value);
    if (text != null && text.isNotEmpty) return text;
  }
  return null;
}

String? timelineCommand(Object? value) {
  if (value is String) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  if (value is List) {
    final text = value
        .map(
          (part) =>
              stringValue(part) ??
              (part is Map || part is List
                  ? jsonEncode(part)
                  : part.toString()),
        )
        .join(' ')
        .trim();
    return text.isEmpty ? null : text;
  }
  return null;
}

String? timelinePath(Map<String, dynamic> raw) {
  return firstTimelineString(<Object?>[
    raw['path'],
    raw['filePath'],
    raw['file'],
    raw['uri'],
  ]);
}

String timelineDisplayPath(String path, String? cwd) {
  if (cwd == null || cwd.isEmpty) return path;
  final normalized = path.replaceAll('\\', '/');
  var root = cwd.replaceAll('\\', '/');
  root = root.replaceFirst(RegExp(r'/+$'), '');
  if (normalized == root) return '.';
  if (normalized.startsWith('$root/')) {
    return normalized.substring(root.length + 1);
  }
  return path;
}

String timelineReasoningText(Map<String, dynamic> raw) {
  final summaries = asJsonList(raw['summaries'])
      .map(asJsonMap)
      .map((item) => stringValue(item['text']))
      .whereType<String>()
      .where((text) => text.isNotEmpty)
      .toList(growable: false);
  if (summaries.isNotEmpty) return summaries.join('\n\n');
  return firstTimelineString(<Object?>[
        raw['rawText'],
        raw['text'],
        raw['summary'],
      ]) ??
      '';
}

String? timelineInlineSummary(String text) {
  if (text.contains('\n') || text.contains('\r')) return null;
  final plain = text
      .replaceAllMapped(
        RegExp(r'!?\[([^\]]*)\]\([^)]+\)'),
        (match) => match.group(1) ?? '',
      )
      .replaceAll(RegExp(r'[`*_~#>]'), '')
      .trim();
  return plain.isNotEmpty && plain.length <= 80 ? plain : null;
}

bool timelineStatusIsActive(String status) {
  return const <String>{
    'pending',
    'running',
    'waitingApproval',
    'waiting_approval',
    'accepted',
  }.contains(status);
}

bool timelineStatusIsFailure(String status) {
  return const <String>{
    'failed',
    'cancelled',
    'interrupted',
    'error',
  }.contains(status);
}

String timelineStatusLabel(String status) {
  return switch (status) {
    'pending' => '等待中',
    'running' => '进行中',
    'waitingApproval' || 'waiting_approval' => '等待回应',
    'done' => '已完成',
    'failed' => '失败',
    'cancelled' => '已取消',
    'interrupted' => '已中断',
    'hidden' => '已隐藏',
    _ => '未知状态',
  };
}

enum TimelineGroupKind { single, tools, reconnect, agents }

class TimelineGroup {
  const TimelineGroup({required this.kind, required this.rows, this.parentId});

  final TimelineGroupKind kind;
  final List<TimelineEntry> rows;
  final String? parentId;

  String get id => rows.first.id;

  bool get isActive => rows.any((row) => timelineStatusIsActive(row.status));

  bool get isFailure =>
      !isActive && rows.any((row) => timelineStatusIsFailure(row.status));

  String get status {
    if (isActive) return 'running';
    for (final row in rows) {
      if (timelineStatusIsFailure(row.status)) return row.status;
    }
    return 'done';
  }

  String get title {
    return switch (kind) {
      TimelineGroupKind.single => '',
      TimelineGroupKind.agents => '${rows.length} 次子 Agent 调用',
      TimelineGroupKind.reconnect =>
        '连接重试 · ${rows.length} 次'
            '${_lastReconnectAttempt()?.let((value) => '（$value）') ?? ''}',
      TimelineGroupKind.tools => <String>[
        if (rows.where((row) => row.isReasoning).isNotEmpty)
          '${rows.where((row) => row.isReasoning).length} 段思考',
        if (rows.where((row) => !row.isReasoning).isNotEmpty)
          '${rows.where((row) => !row.isReasoning).length} 次工具调用',
      ].join(' · '),
    };
  }

  String? _lastReconnectAttempt() {
    String? result;
    final pattern = RegExp(r'\d+\s*/\s*\d+');
    for (final row in rows) {
      final message = TimelineGrouping.reconnectMessage(row);
      if (message == null) continue;
      final match = pattern.firstMatch(message);
      if (match != null) result = match.group(0);
    }
    return result;
  }
}

class TimelineGrouping {
  static List<TimelineGroup> groups(
    List<TimelineEntry> rows, {
    Set<String> interactionTargets = const <String>{},
  }) {
    final result = <TimelineGroup>[];
    final pending = <TimelineEntry>[];
    TimelineGroupKind pendingKind = TimelineGroupKind.single;
    String? pendingParent;

    void flush() {
      if (pending.isEmpty) return;
      result.add(
        TimelineGroup(
          kind: pending.length > 1 ? pendingKind : TimelineGroupKind.single,
          rows: List<TimelineEntry>.unmodifiable(pending),
          parentId: pending.length > 1 ? pendingParent : null,
        ),
      );
      pending.clear();
      pendingKind = TimelineGroupKind.single;
      pendingParent = null;
    }

    for (final row in rows) {
      final key = interactionTargets.contains(row.id)
          ? (TimelineGroupKind.single, null)
          : _groupKind(row);
      if (key.$1 == TimelineGroupKind.single) {
        flush();
        result.add(
          TimelineGroup(
            kind: TimelineGroupKind.single,
            rows: <TimelineEntry>[row],
          ),
        );
        continue;
      }
      if (pendingKind != key.$1 || pendingParent != key.$2) {
        flush();
      }
      pendingKind = key.$1;
      pendingParent = key.$2;
      pending.add(row);
    }
    flush();
    return List<TimelineGroup>.unmodifiable(result);
  }

  static String? reconnectMessage(TimelineEntry item) {
    if (item.type != 'system' || item.status != 'failed') return null;
    final content = item.content;
    final details = nullableJsonMap(content['details']);
    final error = nullableJsonMap(details?['error']);
    final message = firstTimelineString(<Object?>[
      error?['message'],
      details?['message'],
      content['message'],
      content['text'],
    ]);
    return message?.startsWith('Reconnecting...') == true ? message : null;
  }

  static (TimelineGroupKind, String?) _groupKind(TimelineEntry item) {
    if (item.type == 'tool' &&
        stringValue(item.content['kind']) == 'agent_call') {
      final parent = stringValue(item.content['parentItemId']);
      if (parent != null) return (TimelineGroupKind.agents, parent);
    }
    if (reconnectMessage(item) != null) {
      return (TimelineGroupKind.reconnect, null);
    }
    if (item.isReasoning || item.isTool) {
      return (TimelineGroupKind.tools, null);
    }
    return (TimelineGroupKind.single, null);
  }
}

extension _NullableMap<T> on T? {
  R? let<R>(R Function(T value) transform) {
    final value = this;
    return value == null ? null : transform(value);
  }
}

class TimelineTurnAction {
  const TimelineTurnAction({
    required this.replies,
    required this.changes,
    required this.startsMidTurn,
  });

  final List<TimelineEntry> replies;
  final List<TimelineEntry> changes;
  final bool startsMidTurn;

  String get copyText => replies
      .map((row) => row.displayText.trim())
      .where((text) => text.isNotEmpty)
      .join('\n\n');

  bool get hasReplyText =>
      replies.any((row) => row.displayText.trim().isNotEmpty);
}

class TimelineTurnActions {
  static Map<String, TimelineTurnAction> build(
    List<TimelineGroup> groups, {
    required bool suppressLatest,
    bool hasPendingUserMessage = false,
  }) {
    final actions = <String, TimelineTurnAction>{};
    var replies = <TimelineEntry>[];
    var changes = <TimelineEntry>[];
    var startsMidTurn = true;
    String? endGroupId;
    var turnOpen = false;
    var hasActiveItems = false;

    void commit() {
      if (endGroupId != null &&
          (replies.isNotEmpty || changes.isNotEmpty) &&
          !hasActiveItems) {
        actions[endGroupId!] = TimelineTurnAction(
          replies: List<TimelineEntry>.unmodifiable(replies),
          changes: List<TimelineEntry>.unmodifiable(changes),
          startsMidTurn: startsMidTurn,
        );
      }
      replies = <TimelineEntry>[];
      changes = <TimelineEntry>[];
      endGroupId = null;
      turnOpen = false;
      hasActiveItems = false;
    }

    for (final group in groups) {
      if (group.rows.any(timelineStartsVisibleTurn)) {
        commit();
        turnOpen = true;
        startsMidTurn = false;
      }
      final messages = group.rows
          .where((row) => row.type == 'message' && row.role == 'assistant')
          .toList(growable: false);
      final fileChanges = group.rows
          .where(timelineIsFileChange)
          .toList(growable: false);
      if (messages.isNotEmpty || fileChanges.isNotEmpty) turnOpen = true;
      if (!turnOpen) continue;
      endGroupId = group.id;
      replies.addAll(messages);
      changes.addAll(fileChanges);
      hasActiveItems =
          hasActiveItems ||
          group.rows.any((row) => timelineStatusIsActive(row.status));
    }
    if (!suppressLatest || hasPendingUserMessage) commit();
    return actions;
  }
}

bool timelineIsFileChange(TimelineEntry entry) {
  return entry.type == 'file_change' ||
      stringValue(entry.content['kind']) == 'file_change';
}

bool timelineStartsVisibleTurn(TimelineEntry item) {
  if (item.status == 'hidden' ||
      item.type != 'message' ||
      item.role != 'user') {
    return false;
  }
  final source = nullableJsonMap(item.raw['source']);
  final itemType = firstTimelineString(<Object?>[
    source?['itemType'],
    source?['rawType'],
  ]);
  return itemType != 'steeringUserMessage';
}

class TimelineTurnReviewPatch {
  const TimelineTurnReviewPatch({
    required this.id,
    required this.text,
    required this.isDiff,
    required this.additions,
    required this.deletions,
  });

  final String id;
  final String text;
  final bool isDiff;
  final int additions;
  final int deletions;
}

class TimelineTurnReviewFile {
  TimelineTurnReviewFile({
    required this.id,
    required this.path,
    required this.displayPath,
    required this.action,
    required this.patches,
  });

  final String id;
  final String path;
  final String displayPath;
  TimelineFileChangeAction action;
  final List<TimelineTurnReviewPatch> patches;

  String get actionLabel {
    return switch (action) {
      TimelineFileChangeAction.add => '新增',
      TimelineFileChangeAction.modify => '修改',
      TimelineFileChangeAction.delete => '删除',
      TimelineFileChangeAction.rename => '重命名',
      TimelineFileChangeAction.unknown => '变更',
    };
  }

  int get additions =>
      patches.fold(0, (total, patch) => total + patch.additions);

  int get deletions =>
      patches.fold(0, (total, patch) => total + patch.deletions);
}

class TimelineTurnReview {
  const TimelineTurnReview(this.files);

  final List<TimelineTurnReviewFile> files;

  int get additions => files.fold(0, (total, file) => total + file.additions);

  int get deletions => files.fold(0, (total, file) => total + file.deletions);

  static TimelineTurnReview build(
    List<TimelineEntry> items, {
    String? root,
    bool caseInsensitive = false,
  }) {
    final latest = <String, TimelineEntry>{};
    for (final item in items) {
      final previous = latest[item.id];
      if (previous != null &&
          (previous.updatedSeq > item.updatedSeq ||
              (previous.updatedSeq == item.updatedSeq &&
                  previous.revision > item.revision))) {
        continue;
      }
      latest[item.id] = item;
    }
    final orderedItems = latest.values.toList(growable: false)
      ..sort((left, right) {
        final byOrder = left.orderSeq.compareTo(right.orderSeq);
        return byOrder == 0 ? left.id.compareTo(right.id) : byOrder;
      });
    final ordered = <String>[];
    final files = <String, TimelineTurnReviewFile>{};
    for (final item in orderedItems.where(timelineIsFileChange)) {
      final rawChanges = TimelineFileChange.rawChanges(item.content);
      for (var index = 0; index < rawChanges.length; index++) {
        final change = TimelineFileChange(
          raw: rawChanges[index],
          index: index,
          cwd: root,
        );
        final rawPath = change.path;
        if (rawPath == null || rawPath.isEmpty) continue;
        final path = resolvedTimelinePath(rawPath, root);
        final foldsCase =
            caseInsensitive ||
            path.startsWith('/') &&
                RegExp(r'^/[A-Za-z]:/|^//').hasMatch(path) ||
            RegExp(r'^[A-Za-z]:/').hasMatch(path);
        final key = foldsCase ? path.toLowerCase() : path;
        final next = change.action;
        if (files[key]?.action == TimelineFileChangeAction.add &&
            next == TimelineFileChangeAction.delete) {
          files.remove(key);
          ordered.remove(key);
          continue;
        }
        final existing = files[key];
        if (existing == null) {
          ordered.add(key);
          files[key] = TimelineTurnReviewFile(
            id: key,
            path: path,
            displayPath: _turnDisplayPath(
              path,
              root: root,
              caseInsensitive: foldsCase,
            ),
            action: next,
            patches: <TimelineTurnReviewPatch>[],
          );
        } else if (existing.action == TimelineFileChangeAction.delete &&
            next == TimelineFileChangeAction.add) {
          existing.action = TimelineFileChangeAction.modify;
        } else if (next == TimelineFileChangeAction.delete ||
            existing.action != TimelineFileChangeAction.add) {
          existing.action = next;
        }
        final code = change.diff ?? change.code;
        if (code != null && code.isNotEmpty) {
          final counts = change.diff == null
              ? (0, 0)
              : timelineDiffLineCounts(code);
          files[key]!.patches.add(
            TimelineTurnReviewPatch(
              id: '${item.id}:$index',
              text: code,
              isDiff: change.diff != null,
              additions: counts.$1,
              deletions: counts.$2,
            ),
          );
        }
      }
    }
    return TimelineTurnReview(<TimelineTurnReviewFile>[
      for (final key in ordered)
        if (files[key] != null) files[key]!,
    ]);
  }

  static (int, int) timelineDiffLineCounts(String diff) {
    var additions = 0;
    var deletions = 0;
    for (final line in diff.split('\n')) {
      if (line.startsWith('+++ ') || line.startsWith('--- ')) continue;
      if (line.startsWith('+')) {
        additions += 1;
      } else if (line.startsWith('-')) {
        deletions += 1;
      }
    }
    return (additions, deletions);
  }

  static String resolvedTimelinePath(String path, String? root) {
    final value = path.replaceAll('\\', '/');
    final absolute =
        value.startsWith('/') ||
        value.startsWith('~/') ||
        RegExp(r'^[A-Za-z]:/').hasMatch(value);
    final joined = absolute || root == null || root == '.'
        ? value
        : '${root.replaceAll('\\', '/')}/$value';
    final prefix = joined.startsWith('//')
        ? '//'
        : joined.startsWith('/')
        ? '/'
        : '';
    final parts = <String>[];
    for (final part in joined.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..' &&
          parts.isNotEmpty &&
          parts.last != '..' &&
          !parts.last.endsWith(':') &&
          parts.last != '~') {
        parts.removeLast();
      } else if (part == '..' && prefix.isNotEmpty && parts.isEmpty) {
        continue;
      } else {
        parts.add(part);
      }
    }
    return '$prefix${parts.join('/')}';
  }

  static String _turnDisplayPath(
    String path, {
    required String? root,
    required bool caseInsensitive,
  }) {
    if (root == null || root == '.') return path;
    final resolved = resolvedTimelinePath(root, null);
    final prefix = resolved.replaceFirst(RegExp(r'^/+'), '');
    final leading = root.startsWith('//')
        ? '//'
        : root.startsWith('/')
        ? '/'
        : '';
    final normalizedRoot = '$leading$prefix/';
    final matches = caseInsensitive
        ? path.toLowerCase().startsWith(normalizedRoot.toLowerCase())
        : path.startsWith(normalizedRoot);
    return matches ? path.substring(normalizedRoot.length) : path;
  }
}
