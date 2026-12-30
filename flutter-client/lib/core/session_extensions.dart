import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import 'models.dart';

bool jsonValuesEqual(Object? left, Object? right) {
  if (identical(left, right)) return true;
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final entry in left.entries) {
      if (!right.containsKey(entry.key) ||
          !jsonValuesEqual(entry.value, right[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!jsonValuesEqual(left[index], right[index])) return false;
    }
    return true;
  }
  return left == right;
}

Map<String, dynamic>? nullableJsonMap(Object? value) {
  if (value is Map) return asJsonMap(value);
  return null;
}

enum RuntimeNoticeStatus {
  open,
  responding,
  responseAccepted,
  resolving,
  resolved,
  closed,
  expired,
  cancelled,
  failed,
  unknown;

  static RuntimeNoticeStatus parse(Object? value) {
    return switch (stringValue(value)) {
      'open' => RuntimeNoticeStatus.open,
      'responding' => RuntimeNoticeStatus.responding,
      'response_accepted' => RuntimeNoticeStatus.responseAccepted,
      'resolving' => RuntimeNoticeStatus.resolving,
      'resolved' => RuntimeNoticeStatus.resolved,
      'closed' => RuntimeNoticeStatus.closed,
      'expired' => RuntimeNoticeStatus.expired,
      'cancelled' => RuntimeNoticeStatus.cancelled,
      'failed' => RuntimeNoticeStatus.failed,
      _ => RuntimeNoticeStatus.unknown,
    };
  }
}

class RuntimeNoticeBlocking {
  const RuntimeNoticeBlocking({required this.scope, required this.targetId});

  factory RuntimeNoticeBlocking.fromJson(Map<String, dynamic> json) {
    return RuntimeNoticeBlocking(
      scope: stringValue(json['scope']) ?? '',
      targetId: stringValue(json['targetId']) ?? '',
    );
  }

  final String scope;
  final String targetId;
}

class RuntimeNoticeActionInput {
  const RuntimeNoticeActionInput({
    required this.required,
    required this.schema,
    required this.uiSchema,
  });

  factory RuntimeNoticeActionInput.fromJson(Map<String, dynamic> json) {
    return RuntimeNoticeActionInput(
      required: boolValue(json['required']),
      schema: nullableJsonMap(json['schema']),
      uiSchema: nullableJsonMap(json['uiSchema']),
    );
  }

  final bool required;
  final Map<String, dynamic>? schema;
  final Map<String, dynamic>? uiSchema;
}

class RuntimeNoticeAction {
  const RuntimeNoticeAction({
    required this.actionId,
    required this.label,
    required this.style,
    required this.input,
  });

  factory RuntimeNoticeAction.fromJson(Map<String, dynamic> json) {
    return RuntimeNoticeAction(
      actionId: stringValue(json['actionId']) ?? '',
      label: stringValue(json['label']) ?? '',
      style: stringValue(json['style']),
      input: RuntimeNoticeActionInput.fromJson(asJsonMap(json['input'])),
    );
  }

  final String actionId;
  final String label;
  final String? style;
  final RuntimeNoticeActionInput input;
}

class RuntimeNotice {
  const RuntimeNotice({
    required this.raw,
    required this.noticeId,
    required this.type,
    required this.sessionId,
    required this.source,
    required this.title,
    required this.message,
    required this.severity,
    required this.status,
    required this.interactionType,
    required this.blocking,
    required this.responseRequired,
    required this.actions,
    required this.context,
    required this.metadata,
    required this.expiresAt,
    required this.revision,
    required this.createdAt,
    required this.resolvedAt,
  });

  factory RuntimeNotice.fromJson(Map<String, dynamic> json) {
    final blocking = nullableJsonMap(json['blocking']);
    return RuntimeNotice(
      raw: json,
      noticeId: stringValue(json['noticeId']) ?? '',
      type: stringValue(json['type']) ?? '',
      sessionId: stringValue(json['sessionId']) ?? '',
      source: asJsonMap(json['source']),
      title: stringValue(json['title']) ?? '',
      message: stringValue(json['message']),
      severity: stringValue(json['severity']) ?? 'info',
      status: RuntimeNoticeStatus.parse(json['status']),
      interactionType: stringValue(json['interactionType']),
      blocking: blocking == null
          ? null
          : RuntimeNoticeBlocking.fromJson(blocking),
      responseRequired: boolValue(json['responseRequired']),
      actions: asJsonList(json['actions'])
          .map(asJsonMap)
          .map(RuntimeNoticeAction.fromJson)
          .where((action) => action.actionId.isNotEmpty)
          .toList(growable: false),
      context: asJsonMap(json['context']),
      metadata: asJsonMap(json['metadata']),
      expiresAt: parseDate(json['expiresAt']),
      revision: intValue(json['revision'], 1),
      createdAt: parseDate(json['createdAt']),
      resolvedAt: parseDate(json['resolvedAt']),
    );
  }

  final Map<String, dynamic> raw;
  final String noticeId;
  final String type;
  final String sessionId;
  final Map<String, dynamic> source;
  final String title;
  final String? message;
  final String severity;
  final RuntimeNoticeStatus status;
  final String? interactionType;
  final RuntimeNoticeBlocking? blocking;
  final bool responseRequired;
  final List<RuntimeNoticeAction> actions;
  final Map<String, dynamic> context;
  final Map<String, dynamic> metadata;
  final DateTime? expiresAt;
  final int revision;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  String get id => noticeId;

  String get displayTitle {
    if (interactionType != 'approval') return title;
    if (context['approvalSource'] is Map) {
      switch (stringValue(context['kind'])) {
        case 'command':
          return 'Codex 请求执行命令';
        case 'file_change':
          return 'Codex 请求修改文件';
        case 'permissions':
          return 'Codex 请求额外权限';
      }
    }
    if (noticeId.startsWith('notice_claude_approval_')) {
      return 'Claude 请求使用工具';
    }
    return title;
  }

  bool get isInteraction => type == 'interaction';

  bool get isVisible {
    if (type == 'notification') return status == RuntimeNoticeStatus.open;
    if (type != 'interaction') return false;
    return const <RuntimeNoticeStatus>{
      RuntimeNoticeStatus.open,
      RuntimeNoticeStatus.failed,
      RuntimeNoticeStatus.responding,
      RuntimeNoticeStatus.responseAccepted,
      RuntimeNoticeStatus.resolving,
    }.contains(status);
  }

  bool blocks(String sessionId) {
    return isVisible &&
        isInteraction &&
        blocking?.scope == 'session' &&
        blocking?.targetId == sessionId;
  }

  String? get timelineTargetId {
    return stringValue(source['timelineItemId']) ??
        stringValue(context['timelineItemId']);
  }

  bool isExpiredAt(DateTime now) {
    final expires = expiresAt;
    return expires != null && !expires.isAfter(now);
  }

  String? get errorMessage {
    final error = context['error'];
    if (error is Map) {
      return stringValue(error['message']) ?? stringValue(error['code']);
    }
    return stringValue(error);
  }
}

class RuntimeNoticeSnapshot {
  const RuntimeNoticeSnapshot({
    required this.notices,
    required this.serverTime,
  });

  factory RuntimeNoticeSnapshot.fromJson(Map<String, dynamic> json) {
    return RuntimeNoticeSnapshot(
      notices: asJsonList(json['notices'])
          .map(asJsonMap)
          .map(RuntimeNotice.fromJson)
          .where((notice) => notice.noticeId.isNotEmpty)
          .toList(growable: false),
      serverTime: parseDate(json['serverTime']),
    );
  }

  final List<RuntimeNotice> notices;
  final DateTime? serverTime;
}

class NoticeInputQuestionOption {
  const NoticeInputQuestionOption({
    required this.id,
    required this.label,
    required this.detail,
  });

  final String id;
  final String label;
  final String? detail;
}

class NoticeInputQuestion {
  const NoticeInputQuestion({
    required this.id,
    required this.prompt,
    required this.header,
    required this.multiple,
    required this.allowCustom,
    required this.options,
  });

  final String id;
  final String prompt;
  final String? header;
  final bool multiple;
  final bool allowCustom;
  final List<NoticeInputQuestionOption> options;
}

class NoticeInputForm {
  const NoticeInputForm({required this.actionId, required this.questions});

  static NoticeInputForm? fromNotice(RuntimeNotice notice) {
    if (notice.interactionType != 'input_request') return null;
    RuntimeNoticeAction? action;
    for (final candidate in notice.actions) {
      final ui = candidate.input.uiSchema;
      if (stringValue(ui?['component']) == 'inputRequest' &&
          intValue(ui?['version'], -1) == 1) {
        action = candidate;
        break;
      }
    }
    if (action == null) return null;
    final rawQuestions = asJsonList(action.input.uiSchema?['questions']);
    if (rawQuestions.isEmpty) return null;
    final questions = <NoticeInputQuestion>[];
    for (final rawQuestion in rawQuestions) {
      final item = asJsonMap(rawQuestion);
      final id = stringValue(item['id']) ?? '';
      final prompt = stringValue(item['prompt']) ?? '';
      final rawOptions = item['options'];
      if (id.isEmpty || prompt.isEmpty || rawOptions is! List) return null;
      final options = <NoticeInputQuestionOption>[];
      for (final rawOption in rawOptions) {
        final option = asJsonMap(rawOption);
        final optionId = stringValue(option['id']) ?? '';
        final label = stringValue(option['label']) ?? '';
        if (optionId.isEmpty || label.isEmpty) return null;
        options.add(
          NoticeInputQuestionOption(
            id: optionId,
            label: label,
            detail: stringValue(option['description']),
          ),
        );
      }
      if (options.map((option) => option.id).toSet().length != options.length) {
        return null;
      }
      questions.add(
        NoticeInputQuestion(
          id: id,
          prompt: prompt,
          header: stringValue(item['header']),
          multiple: boolValue(item['multiple']),
          allowCustom: item['allowCustom'] != false,
          options: options,
        ),
      );
    }
    if (questions.map((question) => question.id).toSet().length !=
        questions.length) {
      return null;
    }
    return NoticeInputForm(actionId: action.actionId, questions: questions);
  }

  final String actionId;
  final List<NoticeInputQuestion> questions;

  Map<String, dynamic>? payload({
    required Map<String, Set<String>> choices,
    required Map<String, String> custom,
    required Set<String> customQuestions,
  }) {
    final answers = <String, dynamic>{};
    for (final question in questions) {
      final selected = choices[question.id] ?? const <String>{};
      final allowed = question.options.map((option) => option.id).toSet();
      if (!allowed.containsAll(selected)) return null;
      if (!question.multiple && selected.length > 1) return null;
      final text = question.allowCustom && customQuestions.contains(question.id)
          ? (custom[question.id] ?? '').trim()
          : '';
      if (!question.multiple && selected.isNotEmpty && text.isNotEmpty) {
        return null;
      }
      if (selected.isEmpty && text.isEmpty) return null;
      final answer = <String, dynamic>{
        'optionIds': question.options
            .where((option) => selected.contains(option.id))
            .map((option) => option.id)
            .toList(growable: false),
      };
      if (text.isNotEmpty) answer['customText'] = text;
      answers[question.id] = answer;
    }
    return <String, dynamic>{'answers': answers};
  }

  String get signature => jsonEncode(<String, dynamic>{
    'actionId': actionId,
    'questions': questions
        .map(
          (question) => <String, dynamic>{
            'id': question.id,
            'prompt': question.prompt,
            'header': question.header,
            'multiple': question.multiple,
            'allowCustom': question.allowCustom,
            'options': question.options
                .map(
                  (option) => <String, dynamic>{
                    'id': option.id,
                    'label': option.label,
                    'detail': option.detail,
                  },
                )
                .toList(growable: false),
          },
        )
        .toList(growable: false),
  });
}

enum NoticeFieldKind { text, secureText, number, boolean, choice, choices }

class NoticeActionField {
  const NoticeActionField({
    required this.path,
    required this.title,
    required this.detail,
    required this.kind,
    required this.defaultValue,
    required this.options,
  });

  final List<String> path;
  final String title;
  final String? detail;
  final NoticeFieldKind kind;
  final Object? defaultValue;
  final List<Object?> options;

  String get id => jsonEncode(path);
}

class NoticeActionForm {
  const NoticeActionForm({required this.schema, required this.fields});

  static NoticeActionForm? parse(
    Map<String, dynamic> schema, {
    Map<String, dynamic>? uiSchema,
  }) {
    if (stringValue(schema['type']) != 'object') return null;
    final fields = <NoticeActionField>[];
    if (!_read(schema, uiSchema, const <String>[], fields)) return null;
    return NoticeActionForm(schema: schema, fields: fields);
  }

  final Map<String, dynamic> schema;
  final List<NoticeActionField> fields;

  Map<String, dynamic>? payload(Map<String, dynamic> values) {
    var result = <String, dynamic>{};
    for (final field in fields) {
      var value = values.containsKey(field.id)
          ? values[field.id]
          : field.defaultValue;
      if (field.kind == NoticeFieldKind.boolean && value == null) {
        value = false;
      }
      if (field.kind == NoticeFieldKind.number && value is String) {
        if (value.isEmpty) continue;
        final parsed = double.tryParse(value);
        if (parsed == null || !parsed.isFinite) return null;
        value = parsed;
      }
      if (value != null) {
        result = _insertAt(value, field.path, result);
      }
    }
    return _valid(result, schema) ? result : null;
  }

  static bool _read(
    Map<String, dynamic> schema,
    Map<String, dynamic>? ui,
    List<String> path,
    List<NoticeActionField> fields,
  ) {
    if (path.length >= 8) return false;
    final properties = nullableJsonMap(schema['properties']);
    if (properties == null) return false;
    const permittedSchema = <String>{
      'type',
      'title',
      'description',
      'properties',
      'required',
      'additionalProperties',
      r'$schema',
      'metadata',
    };
    if (!schema.keys.every(permittedSchema.contains)) return false;
    if (schema.containsKey('additionalProperties') &&
        schema['additionalProperties'] != false) {
      return false;
    }
    final keys = properties.keys.toList()..sort();
    for (final key in keys) {
      final child = asJsonMap(properties[key]);
      final childUi = nullableJsonMap(ui?[key]);
      if (stringValue(child['type']) == 'object') {
        if (!_read(child, childUi, <String>[...path, key], fields)) {
          return false;
        }
        continue;
      }
      const allowed = <String>{
        'type',
        'title',
        'description',
        'default',
        'enum',
        'minLength',
        'maxLength',
        'pattern',
        'minimum',
        'maximum',
        'items',
        'minItems',
        'maxItems',
        'uniqueItems',
        'metadata',
      };
      if (!child.keys.every(allowed.contains)) return false;
      final NoticeFieldKind kind;
      List<Object?> options = const <Object?>[];
      if (child['enum'] is List) {
        options = List<Object?>.from(child['enum'] as List);
        kind = NoticeFieldKind.choice;
      } else {
        switch (stringValue(child['type'])) {
          case 'string':
            kind =
                const <String>{
                  'password',
                  'secure',
                }.contains(stringValue(childUi?['component']))
                ? NoticeFieldKind.secureText
                : NoticeFieldKind.text;
          case 'boolean':
            kind = NoticeFieldKind.boolean;
          case 'integer':
          case 'number':
            kind = NoticeFieldKind.number;
          case 'array':
            final itemOptions = nullableJsonMap(child['items'])?['enum'];
            if (itemOptions is! List) return false;
            options = List<Object?>.from(itemOptions);
            kind = NoticeFieldKind.choices;
          default:
            return false;
        }
      }
      final metadata = asJsonMap(child['metadata']);
      fields.add(
        NoticeActionField(
          path: <String>[...path, key],
          title: _localizedText(stringValue(child['title']) ?? key, metadata),
          detail: stringValue(child['description']) == null
              ? null
              : _localizedText(
                  stringValue(child['description'])!,
                  metadata,
                  field: 'descriptionKey',
                ),
          kind: kind,
          defaultValue: child['default'],
          options: options,
        ),
      );
    }
    return true;
  }

  static String _localizedText(
    String value,
    Map<String, dynamic> metadata, {
    String field = 'titleKey',
  }) {
    final key = stringValue(metadata[field]);
    if (key == null || key.isEmpty) return value;
    return switch (key) {
      'approve' => '批准',
      'reject' => '拒绝',
      'cancel' => '取消',
      'command' => '命令',
      'file_path' => '文件路径',
      _ => value,
    };
  }

  static Map<String, dynamic> _insertAt(
    Object? value,
    List<String> path,
    Map<String, dynamic> object,
  ) {
    if (path.isEmpty) return asJsonMap(value);
    final result = Map<String, dynamic>.from(object);
    final head = path.first;
    final tail = path.sublist(1);
    if (tail.isEmpty) {
      result[head] = value;
    } else {
      result[head] = _insertAt(value, tail, asJsonMap(result[head]));
    }
    return result;
  }

  static bool _valid(Object? value, Map<String, dynamic> schema) {
    final enumOptions = schema['enum'];
    if (enumOptions is List &&
        !enumOptions.any((option) => jsonValuesEqual(option, value))) {
      return false;
    }
    final type = stringValue(schema['type']);
    if (type == 'object') {
      if (value is! Map) return false;
      final object = asJsonMap(value);
      final required = asJsonList(
        schema['required'],
      ).map(stringValue).whereType<String>();
      if (!required.every((key) => object.containsKey(key))) return false;
      final properties = asJsonMap(schema['properties']);
      for (final entry in object.entries) {
        final child = nullableJsonMap(properties[entry.key]);
        if (child == null || !_valid(entry.value, child)) return false;
      }
      return true;
    }
    if (type == 'string') {
      if (value is! String) return false;
      final length = value.runes.length;
      final minimum = _number(schema['minLength']);
      final maximum = _number(schema['maxLength']);
      if (minimum != null && length < minimum) return false;
      if (maximum != null && length > maximum) return false;
      final pattern = stringValue(schema['pattern']);
      if (pattern != null && !RegExp(pattern).hasMatch(value)) return false;
      return true;
    }
    if (type == 'number' || type == 'integer') {
      if (value is! num || !value.isFinite) return false;
      if (type == 'integer' && value != value.roundToDouble()) return false;
      final minimum = _number(schema['minimum']);
      final maximum = _number(schema['maximum']);
      if (minimum != null && value < minimum) return false;
      if (maximum != null && value > maximum) return false;
      return true;
    }
    if (type == 'boolean') return value is bool;
    if (type == 'array') {
      if (value is! List) return false;
      final itemsSchema = nullableJsonMap(schema['items']);
      if (itemsSchema == null) return false;
      if (schema['uniqueItems'] == true) {
        for (var left = 0; left < value.length; left++) {
          for (var right = left + 1; right < value.length; right++) {
            if (jsonValuesEqual(value[left], value[right])) return false;
          }
        }
      }
      final minimum = _number(schema['minItems']);
      final maximum = _number(schema['maxItems']);
      if (minimum != null && value.length < minimum) return false;
      if (maximum != null && value.length > maximum) return false;
      return value.every((item) => _valid(item, itemsSchema));
    }
    if (type == null) {
      return enumOptions is List &&
          enumOptions.any((option) => jsonValuesEqual(option, value));
    }
    return false;
  }

  static num? _number(Object? value) {
    if (value is num) return value;
    return null;
  }
}

enum NoticeSubmission { idle, sending, accepted, uncertain, unavailable }

class NoticeDraft {
  NoticeDraft(this.notice) : form = NoticeInputForm.fromNotice(notice);

  RuntimeNotice notice;
  NoticeInputForm? form;
  Map<String, Set<String>> choices = <String, Set<String>>{};
  Map<String, String> custom = <String, String>{};
  Set<String> customQuestions = <String>{};
  Map<String, Map<String, dynamic>> fields = <String, Map<String, dynamic>>{};
  Set<String> composingFields = <String>{};
  NoticeSubmission submission = NoticeSubmission.idle;
  String? sendingActionId;
  String? error;
  int submittedRevision = 0;

  String get id => notice.id;
  bool get hasDraft =>
      choices.isNotEmpty || custom.isNotEmpty || fields.isNotEmpty;

  bool get isVisible =>
      submission != NoticeSubmission.unavailable && notice.isVisible;

  bool get blocksSession => notice.blocks(notice.sessionId);

  String? get timelineTargetId => notice.timelineTargetId;

  bool isExpiredAt(DateTime now) => notice.isExpiredAt(now);

  String? get responseError => error ?? notice.errorMessage;

  bool canRespond({required bool fresh, DateTime? now}) {
    return fresh &&
        notice.isInteraction &&
        const <RuntimeNoticeStatus>{
          RuntimeNoticeStatus.open,
          RuntimeNoticeStatus.failed,
        }.contains(notice.status) &&
        submission == NoticeSubmission.idle &&
        composingFields.isEmpty &&
        !isExpiredAt(now ?? DateTime.now());
  }

  bool isSending(RuntimeNoticeAction action) {
    return submission == NoticeSubmission.sending &&
        sendingActionId == action.actionId;
  }

  void update(RuntimeNotice next) {
    if (next.revision < notice.revision) return;
    if (next.revision == notice.revision &&
        jsonValuesEqual(next.raw, notice.raw)) {
      return;
    }
    final nextForm = NoticeInputForm.fromNotice(next);
    final nextSignature = jsonEncode(<String, dynamic>{
      'form': nextForm?.signature,
      'actions': next.actions
          .map(
            (action) => <String, dynamic>{
              'id': action.actionId,
              'label': action.label,
              'style': action.style,
              'required': action.input.required,
              'schema': action.input.schema,
              'uiSchema': action.input.uiSchema,
            },
          )
          .toList(growable: false),
    });
    final currentSignature = jsonEncode(<String, dynamic>{
      'form': form?.signature,
      'actions': notice.actions
          .map(
            (action) => <String, dynamic>{
              'id': action.actionId,
              'label': action.label,
              'style': action.style,
              'required': action.input.required,
              'schema': action.input.schema,
              'uiSchema': action.input.uiSchema,
            },
          )
          .toList(growable: false),
    });
    if (nextSignature != currentSignature) {
      choices = <String, Set<String>>{};
      custom = <String, String>{};
      customQuestions = <String>{};
      fields = <String, Map<String, dynamic>>{};
      composingFields = <String>{};
      submission = NoticeSubmission.idle;
      sendingActionId = null;
      error = null;
    }
    if (next.revision > submittedRevision &&
        next.status == RuntimeNoticeStatus.failed) {
      submission = NoticeSubmission.idle;
      sendingActionId = null;
      error = next.errorMessage;
    }
    if (submission == NoticeSubmission.unavailable &&
        next.revision > submittedRevision) {
      submission = NoticeSubmission.idle;
      sendingActionId = null;
    }
    notice = next;
    form = nextForm;
  }

  void select(String optionId, NoticeInputQuestion question) {
    final selected = <String>{...?choices[question.id]};
    if (question.multiple) {
      if (!selected.add(optionId)) selected.remove(optionId);
    } else {
      selected
        ..clear()
        ..add(optionId);
    }
    choices = <String, Set<String>>{...choices, question.id: selected};
    if (!question.multiple) {
      custom = <String, String>{...custom}..remove(question.id);
      customQuestions = <String>{...customQuestions}..remove(question.id);
    }
  }

  void setCustom(String text, NoticeInputQuestion question) {
    if (!question.allowCustom) return;
    setCustomSelected(true, question);
    custom = <String, String>{...custom, question.id: text};
  }

  void setCustomSelected(bool selected, NoticeInputQuestion question) {
    if (!question.allowCustom) return;
    if (selected) {
      customQuestions = <String>{...customQuestions, question.id};
      if (!question.multiple) {
        choices = <String, Set<String>>{...choices, question.id: <String>{}};
      }
    } else {
      customQuestions = <String>{...customQuestions}..remove(question.id);
      custom = <String, String>{...custom}..remove(question.id);
    }
  }

  Map<String, dynamic>? payloadFor(RuntimeNoticeAction action) {
    if (form?.actionId == action.actionId) {
      return form?.payload(
        choices: choices,
        custom: custom,
        customQuestions: customQuestions,
      );
    }
    final schema = action.input.schema;
    if (schema == null) return null;
    final parsed = NoticeActionForm.parse(
      schema,
      uiSchema: action.input.uiSchema,
    );
    if (parsed == null) return null;
    return parsed.payload(fields[action.actionId] ?? <String, dynamic>{});
  }

  bool hasValidInput(RuntimeNoticeAction action) {
    if (form?.actionId == action.actionId) {
      return payloadFor(action) != null;
    }
    if (action.input.schema != null) {
      return payloadFor(action) != null ||
          (!action.input.required &&
              (fields[action.actionId] ?? const <String, dynamic>{}).isEmpty);
    }
    return !action.input.required;
  }

  void begin(String actionId) {
    submittedRevision = notice.revision;
    submission = NoticeSubmission.sending;
    sendingActionId = actionId;
    error = null;
  }

  void accepted() {
    if (notice.revision > submittedRevision &&
        notice.status == RuntimeNoticeStatus.failed) {
      submission = NoticeSubmission.idle;
      sendingActionId = null;
    } else {
      submission = NoticeSubmission.accepted;
      sendingActionId = null;
    }
  }

  void fail(Object failure) {
    if (const <RuntimeNoticeStatus>{
      RuntimeNoticeStatus.resolved,
      RuntimeNoticeStatus.closed,
      RuntimeNoticeStatus.expired,
      RuntimeNoticeStatus.cancelled,
    }.contains(notice.status)) {
      return;
    }
    if (const <RuntimeNoticeStatus>{
      RuntimeNoticeStatus.responding,
      RuntimeNoticeStatus.responseAccepted,
      RuntimeNoticeStatus.resolving,
    }.contains(notice.status)) {
      submission = NoticeSubmission.accepted;
      sendingActionId = null;
      return;
    }
    final message = failure is AppException ? failure.message : '$failure';
    final status = failure is AppException ? failure.statusCode : null;
    error = message;
    final missing =
        status == 404 ||
        const <String>{
          'not_found',
          'notice_not_found',
          'interaction_not_found',
          'request_not_found',
          'approval_not_found',
        }.any(message.contains);
    final definitelyRejected =
        status != null &&
        const <int>{400, 401, 403, 405, 409, 410, 422}.contains(status);
    if (missing) {
      submission = NoticeSubmission.unavailable;
      sendingActionId = null;
    } else if (definitelyRejected ||
        (notice.revision > submittedRevision &&
            notice.status == RuntimeNoticeStatus.failed)) {
      submission = NoticeSubmission.idle;
      sendingActionId = null;
    } else {
      submission = NoticeSubmission.uncertain;
      sendingActionId = null;
    }
  }

  void acknowledgeUncertain() {
    if (submission != NoticeSubmission.uncertain) return;
    submission = NoticeSubmission.idle;
    sendingActionId = null;
    error = null;
  }
}

class NoticeActionPresentation {
  NoticeActionPresentation(List<RuntimeNoticeAction> actions)
    : direct = <RuntimeNoticeAction>[],
      more = <RuntimeNoticeAction>[] {
    final primary =
        actions.where((action) => action.style == 'primary').firstOrNull ??
        actions
            .where(
              (action) => !const <String>{
                'reject',
                'cancel',
                'dismiss',
              }.contains(action.actionId),
            )
            .firstOrNull;
    final negative =
        actions.where((action) => action.actionId == 'reject').firstOrNull ??
        actions
            .where(
              (action) =>
                  const <String>{'cancel', 'dismiss'}.contains(action.actionId),
            )
            .firstOrNull;
    final selected = <RuntimeNoticeAction>[?primary, ?negative];
    if (selected.isEmpty && actions.isNotEmpty) selected.add(actions.first);
    final seen = <String>{};
    direct.addAll(selected.where((action) => seen.add(action.actionId)));
    more.addAll(actions.where((action) => !seen.contains(action.actionId)));
  }

  final List<RuntimeNoticeAction> direct;
  final List<RuntimeNoticeAction> more;

  static String title(
    RuntimeNoticeAction action, {
    required RuntimeNotice notice,
  }) {
    return switch (action.actionId) {
      'approve' => '批准',
      'approve_for_session' => '本会话批准',
      'reject' => '拒绝',
      'cancel' => notice.interactionType == 'approval' ? '取消本轮' : '取消',
      'dismiss' => '取消',
      'submit' => '提交',
      _ => action.label,
    };
  }

  static String symbol(RuntimeNoticeAction action) {
    return switch (action.actionId) {
      'reject' || 'cancel' || 'dismiss' => 'xmark',
      'approve_for_session' => 'checkmark.shield',
      _ => 'checkmark',
    };
  }
}

enum SessionQueueItemStatus {
  queued,
  sending,
  failed,
  unknown;

  static SessionQueueItemStatus parse(Object? value) {
    return switch (stringValue(value)) {
      'queued' => SessionQueueItemStatus.queued,
      'sending' => SessionQueueItemStatus.sending,
      'failed' => SessionQueueItemStatus.failed,
      _ => SessionQueueItemStatus.unknown,
    };
  }
}

class SessionQueueAttachment {
  const SessionQueueAttachment({
    required this.fileId,
    required this.name,
    required this.mediaType,
    required this.size,
  });

  factory SessionQueueAttachment.fromJson(Map<String, dynamic> json) {
    return SessionQueueAttachment(
      fileId: stringValue(json['fileId']) ?? '',
      name: stringValue(json['name']),
      mediaType: stringValue(json['mediaType']),
      size: json['size'] is num ? (json['size'] as num).toInt() : null,
    );
  }

  final String fileId;
  final String? name;
  final String? mediaType;
  final int? size;
}

class SessionQueueItem {
  const SessionQueueItem({
    required this.messageId,
    required this.sessionId,
    required this.clientMessageId,
    required this.content,
    required this.attachments,
    required this.status,
    required this.position,
    required this.interruptRequested,
    required this.errorMessage,
  });

  factory SessionQueueItem.fromJson(Map<String, dynamic> json) {
    final error = nullableJsonMap(json['error']);
    return SessionQueueItem(
      messageId: stringValue(json['messageId']) ?? '',
      sessionId: stringValue(json['sessionId']) ?? '',
      clientMessageId: stringValue(json['clientMessageId']) ?? '',
      content: stringValue(json['content']) ?? '',
      attachments: asJsonList(json['attachments'])
          .map(asJsonMap)
          .map(SessionQueueAttachment.fromJson)
          .toList(growable: false),
      status: SessionQueueItemStatus.parse(json['status']),
      position: intValue(json['position']),
      interruptRequested: boolValue(json['interruptRequested']),
      errorMessage:
          stringValue(error?['message']) ?? stringValue(error?['code']),
    );
  }

  final String messageId;
  final String sessionId;
  final String clientMessageId;
  final String content;
  final List<SessionQueueAttachment> attachments;
  final SessionQueueItemStatus status;
  final int position;
  final bool interruptRequested;
  final String? errorMessage;

  String get id => messageId;
  bool get isEditable => status != SessionQueueItemStatus.sending;
}

enum SessionQueuePause { failed, error }

class SessionQueueState {
  const SessionQueueState({
    required this.sessionId,
    required this.revision,
    required this.items,
  });

  factory SessionQueueState.fromJson(Map<String, dynamic> json) {
    return SessionQueueState(
      sessionId: stringValue(json['sessionId']) ?? '',
      revision: intValue(json['revision']),
      items: asJsonList(json['items'])
          .map(asJsonMap)
          .map(SessionQueueItem.fromJson)
          .where((item) => item.messageId.isNotEmpty)
          .toList(growable: false),
    );
  }

  final String sessionId;
  final int revision;
  final List<SessionQueueItem> items;

  static const Set<SessionStatus> busyStatuses = <SessionStatus>{
    SessionStatus.running,
    SessionStatus.waiting,
    SessionStatus.pending,
    SessionStatus.waitingApproval,
    SessionStatus.blocked,
    SessionStatus.stopping,
  };

  static SessionQueueState? merge(
    SessionQueueState? current,
    SessionQueueState? next,
  ) {
    if (next == null) return current;
    if (current != null &&
        current.sessionId == next.sessionId &&
        current.revision > next.revision) {
      return current;
    }
    return next;
  }

  static bool messageMustWait(SessionStatus status, SessionQueueState? queue) {
    return busyStatuses.contains(status) || (queue?.items.isNotEmpty ?? false);
  }

  SessionQueuePause? pause(SessionStatus status) {
    if (items.isEmpty) return null;
    final head = items.first;
    if (head.status == SessionQueueItemStatus.failed) {
      return SessionQueuePause.failed;
    }
    if (status == SessionStatus.error &&
        head.status == SessionQueueItemStatus.queued) {
      return SessionQueuePause.error;
    }
    return null;
  }
}

enum MessageDelivery {
  send,
  queue,
  interrupt,
  steer;

  String? get queueField {
    return switch (this) {
      MessageDelivery.queue => 'auto',
      MessageDelivery.interrupt => 'interrupt',
      MessageDelivery.send || MessageDelivery.steer => null,
    };
  }
}

class PlanDocument {
  const PlanDocument({
    required this.planId,
    required this.revision,
    required this.contentHash,
    required this.title,
    required this.markdown,
    required this.createdAt,
  });

  factory PlanDocument.fromJson(Map<String, dynamic> json) {
    return PlanDocument(
      planId: stringValue(json['planId']) ?? '',
      revision: intValue(json['revision'], 1),
      contentHash: stringValue(json['contentHash']) ?? '',
      title: stringValue(json['title']) ?? '',
      markdown: stringValue(json['markdown']) ?? '',
      createdAt: parseDate(json['createdAt']),
    );
  }

  final String planId;
  final int revision;
  final String contentHash;
  final String title;
  final String markdown;
  final DateTime? createdAt;

  String get id => '$planId:$revision';
}

class PlanDraft {
  const PlanDraft({
    required this.draftId,
    required this.content,
    required this.contentState,
    required this.planId,
    required this.revision,
  });

  factory PlanDraft.fromJson(Map<String, dynamic> json) {
    return PlanDraft(
      draftId: stringValue(json['draftId']) ?? '',
      content: stringValue(json['content']) ?? '',
      contentState: stringValue(json['contentState']) ?? '',
      planId: stringValue(json['planId']) ?? '',
      revision: intValue(json['revision'], 1),
    );
  }

  final String draftId;
  final String content;
  final String contentState;
  final String planId;
  final int revision;
}

class PlanExecution {
  const PlanExecution({required this.status, required this.retryable});

  factory PlanExecution.fromJson(Map<String, dynamic> json) {
    return PlanExecution(
      status: stringValue(json['status']) ?? '',
      retryable: json['retryable'] == null
          ? null
          : boolValue(json['retryable']),
    );
  }

  final String status;
  final bool? retryable;
}

class PlanReview {
  const PlanReview({
    required this.reviewId,
    required this.planId,
    required this.planRevision,
    required this.contentHash,
    required this.status,
    required this.actions,
  });

  factory PlanReview.fromJson(Map<String, dynamic> json) {
    return PlanReview(
      reviewId: stringValue(json['reviewId']) ?? '',
      planId: stringValue(json['planId']) ?? '',
      planRevision: intValue(json['planRevision'], 1),
      contentHash: stringValue(json['contentHash']) ?? '',
      status: stringValue(json['status']) ?? '',
      actions: asJsonList(
        json['actions'],
      ).map(stringValue).whereType<String>().toList(growable: false),
    );
  }

  final String reviewId;
  final String planId;
  final int planRevision;
  final String contentHash;
  final String status;
  final List<String> actions;
}

class PlanningCapabilities {
  const PlanningCapabilities({required this.supported, required this.actions});

  factory PlanningCapabilities.fromJson(Map<String, dynamic> json) {
    return PlanningCapabilities(
      supported: boolValue(json['supported']),
      actions: asJsonList(
        json['actions'],
      ).map(stringValue).whereType<String>().toList(growable: false),
    );
  }

  final bool supported;
  final List<String> actions;
}

class PlanningState {
  const PlanningState({
    required this.sessionId,
    required this.effectiveMode,
    required this.freshness,
    required this.epoch,
    required this.revision,
    required this.draft,
    required this.proposal,
    required this.proposals,
    required this.review,
    required this.execution,
    required this.capabilities,
  });

  factory PlanningState.fromJson(Map<String, dynamic> json) {
    final draft = nullableJsonMap(json['draft']);
    final proposal = nullableJsonMap(json['proposal']);
    final review = nullableJsonMap(json['review']);
    final execution = nullableJsonMap(json['execution']);
    final capabilities = nullableJsonMap(json['capabilities']);
    return PlanningState(
      sessionId: stringValue(json['sessionId']) ?? '',
      effectiveMode: stringValue(json['effectiveMode']) ?? 'unknown',
      freshness: stringValue(json['freshness']) ?? 'unknown',
      epoch: stringValue(json['epoch']) ?? '',
      revision: intValue(json['revision']),
      draft: draft == null ? null : PlanDraft.fromJson(draft),
      proposal: proposal == null ? null : PlanDocument.fromJson(proposal),
      proposals: asJsonList(json['proposals'])
          .map(asJsonMap)
          .map(PlanDocument.fromJson)
          .where((document) => document.planId.isNotEmpty)
          .toList(growable: false),
      review: review == null ? null : PlanReview.fromJson(review),
      execution: execution == null ? null : PlanExecution.fromJson(execution),
      capabilities: capabilities == null
          ? null
          : PlanningCapabilities.fromJson(capabilities),
    );
  }

  final String sessionId;
  final String effectiveMode;
  final String freshness;
  final String epoch;
  final int revision;
  final PlanDraft? draft;
  final PlanDocument? proposal;
  final List<PlanDocument> proposals;
  final PlanReview? review;
  final PlanExecution? execution;
  final PlanningCapabilities? capabilities;

  List<PlanDocument> get documents {
    final values = <PlanDocument>[...proposals, ?proposal];
    final seen = <String>{};
    return values
        .where((document) => seen.add(document.id))
        .toList(growable: false);
  }

  PlanningState merge(PlanningState next) {
    if (next.sessionId.isNotEmpty && next.sessionId != sessionId) return this;
    if (epoch == next.epoch && revision > next.revision) return this;
    var result = next;
    if (result.capabilities == null && capabilities != null) {
      result = PlanningState(
        sessionId: result.sessionId,
        effectiveMode: result.effectiveMode,
        freshness: result.freshness,
        epoch: result.epoch,
        revision: result.revision,
        draft: result.draft,
        proposal: result.proposal,
        proposals: result.proposals,
        review: result.review,
        execution: result.execution,
        capabilities: capabilities,
      );
    }
    final seen = <String>{};
    final mergedDocuments =
        <PlanDocument>[...documents, ...result.proposals, ?result.proposal]
            .where((document) {
              final key = document.contentHash.isEmpty
                  ? document.id
                  : document.contentHash;
              return seen.add(key);
            })
            .toList(growable: false);
    return PlanningState(
      sessionId: result.sessionId,
      effectiveMode: result.effectiveMode,
      freshness: result.freshness,
      epoch: result.epoch,
      revision: result.revision,
      draft: result.draft,
      proposal: result.proposal,
      proposals: mergedDocuments,
      review: result.review,
      execution: result.execution,
      capabilities: result.capabilities,
    );
  }
}

class PlanningCommand {
  const PlanningCommand({required this.command, this.content});

  static PlanningCommand? parse(String text) {
    final value = text.trimLeft();
    if (!value.startsWith('/plan')) return null;
    final suffix = value.substring(5);
    if (suffix.isNotEmpty && suffix.trimLeft().length == suffix.length) {
      return null;
    }
    final token = suffix.trim();
    final task = suffix.isEmpty ? '' : suffix.substring(1).trim();
    if (token == 'off') {
      return const PlanningCommand(command: 'exit_plan');
    }
    if (token.isEmpty) {
      return const PlanningCommand(command: 'enter_plan');
    }
    return PlanningCommand(command: 'submit_task', content: task);
  }

  final String command;
  final String? content;
}

class PlanTimeline {
  static Map<String, int> latestRevisions(List<PlanDocument> documents) {
    final result = <String, int>{};
    for (final document in documents) {
      result[document.planId] = math.max(
        result[document.planId] ?? 0,
        document.revision,
      );
    }
    return result;
  }

  static String? status(PlanningState? state, PlanDocument document) {
    final review = state?.review;
    if (review == null ||
        review.planId != document.planId ||
        review.planRevision != document.revision) {
      return null;
    }
    return switch (review.status) {
      'approved' => switch (state?.execution?.status) {
        'started' => '已执行',
        'rejected' => '已同意，执行未启动',
        _ => '已同意',
      },
      'open' => '待确认',
      'responding' => '正在确认',
      'revision_requested' => '已请求修改',
      'dismissed' => '未执行',
      'withdrawn' => '已撤回',
      'unknown' => '结果待核对',
      _ => null,
    };
  }

  static String contentHash(String text) {
    return 'sha256:${sha256.convert(utf8.encode(text))}';
  }
}

class Goal {
  const Goal({
    required this.id,
    required this.objective,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.lastReason,
    required this.timeUsedSeconds,
    required this.tokensUsed,
    required this.tokenBudget,
    required this.sourceTurnId,
  });

  factory Goal.fromJson(Map<String, dynamic> json) {
    return Goal(
      id: stringValue(json['id']) ?? '',
      objective: stringValue(json['objective']) ?? '',
      status: stringValue(json['status']) ?? '',
      createdAt: parseDate(json['createdAt']),
      updatedAt: parseDate(json['updatedAt']),
      lastReason: stringValue(json['lastReason']),
      timeUsedSeconds: json['timeUsedSeconds'] == null
          ? null
          : intValue(json['timeUsedSeconds']),
      tokensUsed: json['tokensUsed'] == null
          ? null
          : intValue(json['tokensUsed']),
      tokenBudget: json['tokenBudget'] == null
          ? null
          : intValue(json['tokenBudget']),
      sourceTurnId: stringValue(json['sourceTurnId']),
    );
  }

  final String id;
  final String objective;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? lastReason;
  final int? timeUsedSeconds;
  final int? tokensUsed;
  final int? tokenBudget;
  final String? sourceTurnId;
}

class GoalCapabilities {
  const GoalCapabilities({required this.supported, required this.actions});

  factory GoalCapabilities.fromJson(Map<String, dynamic> json) {
    return GoalCapabilities(
      supported: boolValue(json['supported']),
      actions: asJsonList(
        json['actions'],
      ).map(stringValue).whereType<String>().toList(growable: false),
    );
  }

  final bool supported;
  final List<String> actions;
}

class GoalState {
  const GoalState({
    required this.sessionId,
    required this.revision,
    required this.pendingOperationId,
    required this.freshness,
    required this.goal,
    required this.lastOutcome,
    required this.capabilities,
  });

  factory GoalState.fromJson(Map<String, dynamic> json) {
    final goal = nullableJsonMap(json['goal']);
    final lastOutcome = nullableJsonMap(json['lastOutcome']);
    final capabilities = nullableJsonMap(json['capabilities']);
    return GoalState(
      sessionId: stringValue(json['sessionId']) ?? '',
      revision: json['revision'] == null ? null : intValue(json['revision']),
      pendingOperationId: stringValue(json['pendingOperationId']),
      freshness: stringValue(json['freshness']),
      goal: goal == null ? null : Goal.fromJson(goal),
      lastOutcome: lastOutcome == null ? null : Goal.fromJson(lastOutcome),
      capabilities: capabilities == null
          ? null
          : GoalCapabilities.fromJson(capabilities),
    );
  }

  final String sessionId;
  final int? revision;
  final String? pendingOperationId;
  final String? freshness;
  final Goal? goal;
  final Goal? lastOutcome;
  final GoalCapabilities? capabilities;
}

class GoalResponse {
  const GoalResponse({
    required this.operationId,
    required this.ok,
    required this.outcome,
    required this.message,
    required this.state,
  });

  factory GoalResponse.fromJson(Map<String, dynamic> json) {
    final state = nullableJsonMap(json['state']);
    return GoalResponse(
      operationId: stringValue(json['operationId']) ?? '',
      ok: boolValue(json['ok']),
      outcome: stringValue(json['outcome']) ?? '',
      message: stringValue(json['message']),
      state: state == null ? null : GoalState.fromJson(state),
    );
  }

  final String operationId;
  final bool ok;
  final String outcome;
  final String? message;
  final GoalState? state;
}

class PlanningResponse {
  const PlanningResponse({
    required this.operationId,
    required this.ok,
    required this.outcome,
    required this.message,
    required this.state,
  });

  factory PlanningResponse.fromJson(Map<String, dynamic> json) {
    final state = nullableJsonMap(json['state']);
    return PlanningResponse(
      operationId: stringValue(json['operationId']) ?? '',
      ok: boolValue(json['ok']),
      outcome: stringValue(json['outcome']) ?? '',
      message: stringValue(json['message']),
      state: state == null ? null : PlanningState.fromJson(state),
    );
  }

  final String operationId;
  final bool ok;
  final String outcome;
  final String? message;
  final PlanningState? state;
}

enum TimelineDiffKind { add, delete, hunk, file, context, annotation }

class TimelineDiffLine {
  const TimelineDiffLine({
    required this.index,
    required this.kind,
    required this.text,
    required this.oldLine,
    required this.newLine,
  });

  final int index;
  final TimelineDiffKind kind;
  final String text;
  final int? oldLine;
  final int? newLine;

  String get sign {
    return switch (kind) {
      TimelineDiffKind.add => '+',
      TimelineDiffKind.delete => '−',
      _ => '',
    };
  }
}

class TimelineDiff {
  TimelineDiff(String code) : lines = _parse(code);

  final List<TimelineDiffLine> lines;

  static bool isUnified(String code) {
    return code.contains('\n@@ ') ||
        code.startsWith('@@ ') ||
        code.contains('\ndiff --git ') ||
        code.startsWith('diff --git ');
  }

  static final RegExp _hunkHeader = RegExp(
    r'^@@\s+-(\d+)(?:,\d+)?\s+\+(\d+)(?:,\d+)?\s+@@',
  );

  static List<TimelineDiffLine> _parse(String code) {
    int? oldLine;
    int? newLine;
    final result = <TimelineDiffLine>[];
    final rawLines = code.split('\n');
    for (var index = 0; index < rawLines.length; index++) {
      final text = rawLines[index];
      TimelineDiffKind kind;
      if (text.startsWith('@@')) {
        kind = TimelineDiffKind.hunk;
        final match = _hunkHeader.firstMatch(text);
        oldLine = match == null ? null : int.tryParse(match.group(1)!);
        newLine = match == null ? null : int.tryParse(match.group(2)!);
      } else if (const <String>[
        'diff --git',
        'index ',
        '--- ',
        '+++ ',
      ].any(text.startsWith)) {
        kind = TimelineDiffKind.file;
        oldLine = null;
        newLine = null;
      } else if (text.startsWith(r'\')) {
        kind = TimelineDiffKind.annotation;
      } else if (text.startsWith('+')) {
        kind = TimelineDiffKind.add;
      } else if (text.startsWith('-')) {
        kind = TimelineDiffKind.delete;
      } else {
        kind = TimelineDiffKind.context;
      }
      final numbered = const <TimelineDiffKind>{
        TimelineDiffKind.add,
        TimelineDiffKind.delete,
        TimelineDiffKind.context,
      }.contains(kind);
      final stripped =
          (kind == TimelineDiffKind.add ||
                  kind == TimelineDiffKind.delete ||
                  (kind == TimelineDiffKind.context && text.startsWith(' '))) &&
              text.isNotEmpty
          ? text.substring(1)
          : text;
      result.add(
        TimelineDiffLine(
          index: index,
          kind: kind,
          text: stripped,
          oldLine: numbered && kind != TimelineDiffKind.add ? oldLine : null,
          newLine: numbered && kind != TimelineDiffKind.delete ? newLine : null,
        ),
      );
      if (numbered) {
        if (kind != TimelineDiffKind.add) {
          oldLine = oldLine == null ? null : oldLine + 1;
        }
        if (kind != TimelineDiffKind.delete) {
          newLine = newLine == null ? null : newLine + 1;
        }
      }
    }
    return result;
  }
}

DateTime? latestUserMessageStartedAt(List<TimelineEntry> items) {
  for (var index = items.length - 1; index >= 0; index--) {
    final item = items[index];
    if (item.isLocal || item.type != 'message' || !item.isUser) continue;
    final createdAt = item.createdAt;
    if (createdAt != null) return createdAt;
  }
  return null;
}

bool isAssistantResponseContent(TimelineEntry item) {
  if (item.isHidden) return false;
  if (item.isReasoning || item.isTool) return true;
  return item.isAssistant &&
      (item.displayText.trim().isNotEmpty || item.attachments.isNotEmpty);
}

bool hasAssistantResponseAfterLatestUser(List<TimelineEntry> items) {
  var lastUserIndex = -1;
  for (var index = 0; index < items.length; index++) {
    if (items[index].isUser && !items[index].isHidden) lastUserIndex = index;
  }
  if (lastUserIndex < 0) return false;
  final user = items[lastUserIndex];
  if (user.isLocal || user.type != 'message') return false;
  for (var index = lastUserIndex + 1; index < items.length; index++) {
    if (isAssistantResponseContent(items[index])) return true;
  }
  return false;
}

bool shouldShowActiveTaskElapsed(
  SessionStatus status,
  List<TimelineEntry> items,
) {
  if (status != SessionStatus.running) return false;
  if (latestUserMessageStartedAt(items) == null) return false;
  return hasAssistantResponseAfterLatestUser(items);
}

String formatRuntimeElapsed(Duration elapsed) {
  final totalSeconds = elapsed.inSeconds < 0 ? 0 : elapsed.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final secondsText = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$secondsText';
  }
  return '$minutes:$secondsText';
}

String formatGoalDuration(int seconds) {
  final duration = Duration(seconds: seconds);
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final secs = duration.inSeconds.remainder(60);
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}:'
      '${secs.toString().padLeft(2, '0')}';
}
