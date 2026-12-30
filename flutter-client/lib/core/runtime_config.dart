import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'models.dart';

String _jsonKey(Object? value) {
  if (value is Map) {
    final entries = <MapEntry<String, Object?>>[
      for (final entry in value.entries)
        MapEntry(entry.key.toString(), entry.value),
    ]..sort((left, right) => left.key.compareTo(right.key));
    return '{${entries.map((entry) => '${jsonEncode(entry.key)}:${_jsonKey(entry.value)}').join(',')}}';
  }
  if (value is List) {
    return '[${value.map(_jsonKey).join(',')}]';
  }
  return jsonEncode(value);
}

Object? _cloneJson(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key.toString(): _cloneJson(entry.value),
    };
  }
  if (value is List) {
    return value.map(_cloneJson).toList(growable: true);
  }
  return value;
}

Map<String, dynamic> _cloneMap(Map<String, dynamic> value) {
  return _cloneJson(value)! as Map<String, dynamic>;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const <String, dynamic>{};
}

List<dynamic> _list(Object? value) {
  return value is List ? value : const <dynamic>[];
}

String? _string(Object? value) {
  if (value is String) return value;
  if (value is num || value is bool) return value.toString();
  return null;
}

num? _number(Object? value) {
  if (value is num) return value;
  return null;
}

int? _integer(Object? value) {
  final number = _number(value);
  if (number == null || !number.isFinite) return null;
  if (number is int) return number;
  if (number == number.roundToDouble()) return number.toInt();
  return null;
}

String? _objectString(Map<String, dynamic> map, String key) {
  return _string(map[key]);
}

Map<String, dynamic>? _objectMap(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return _map(value);
  return null;
}

List<dynamic>? _objectList(Map<String, dynamic> map, String key) {
  final value = map[key];
  return value is List ? value : null;
}

String displayString(Object? value) {
  if (value is String) return value;
  if (value is num || value is bool) return value.toString();
  if (value is List) return value.map(displayString).join(', ');
  if (value is Map) {
    final detail = value['detail'];
    if (detail != null) return displayString(detail);
    final message = value['message'];
    if (message != null) return displayString(message);
  }
  if (value == null) return '请求失败';
  return value.toString();
}

class RuntimeConfigDescriptor {
  const RuntimeConfigDescriptor({
    required this.revision,
    required this.schema,
    required this.uiSchema,
    required this.defaults,
    required this.metadata,
  });

  factory RuntimeConfigDescriptor.fromJson(Object? raw) {
    final json = _map(raw);
    return RuntimeConfigDescriptor(
      revision: intValue(json['revision']),
      schema: _cloneJson(json['schema']),
      uiSchema: _cloneJson(json['uiSchema']),
      defaults: _cloneMap(_map(json['defaults'])),
      metadata: _cloneMap(_map(json['metadata'])),
    );
  }

  final int revision;
  final Object? schema;
  final Object? uiSchema;
  final Map<String, dynamic> defaults;
  final Map<String, dynamic> metadata;

  Map<String, dynamic>? get schemaMap {
    final value = schema;
    return value is Map ? _map(value) : null;
  }

  Map<String, dynamic> get uiSchemaMap => _map(uiSchema);
}

class RuntimeTypeDescriptor {
  const RuntimeTypeDescriptor({
    required this.connectorId,
    required this.runtimeTypeId,
    required this.implementationType,
    required this.displayName,
    required this.description,
    required this.present,
    required this.available,
    required this.reason,
    required this.recommended,
    required this.recommendationRank,
    required this.discovery,
    required this.configSchema,
    required this.schema,
    required this.uiSchema,
    required this.defaults,
    required this.capabilities,
    required this.metadata,
    required this.instancePolicy,
    required this.maxInstances,
    required this.maturity,
    required this.lastDiscoveredAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory RuntimeTypeDescriptor.fromJson(Map<String, dynamic> json) {
    final descriptorRaw = json['configSchema'];
    final descriptor = descriptorRaw is Map
        ? RuntimeConfigDescriptor.fromJson(descriptorRaw)
        : null;
    return RuntimeTypeDescriptor(
      connectorId: stringValue(json['connectorId']) ?? '',
      runtimeTypeId:
          stringValue(json['runtimeType']) ?? stringValue(json['type']) ?? '',
      implementationType: stringValue(json['implementationType']),
      displayName:
          stringValue(json['displayName']) ??
          stringValue(json['runtimeType']) ??
          'Agent',
      description: stringValue(json['description']),
      present: boolValue(json['present'], true),
      available: boolValue(json['available'], true),
      reason: stringValue(json['reason']),
      recommended: boolValue(json['recommended']),
      recommendationRank: _integer(json['recommendationRank']),
      discovery: _cloneJson(json['discovery']),
      configSchema: descriptor,
      schema: _cloneJson(descriptor?.schema ?? json['schema']),
      uiSchema: _cloneJson(descriptor?.uiSchema ?? json['uiSchema']),
      defaults: _cloneMap(
        _map(descriptor?.defaults ?? asJsonMap(json['defaults'])),
      ),
      capabilities: _map(
        json['capabilities'],
      ).map((key, value) => MapEntry(key, boolValue(value))),
      metadata: _cloneJson(json['metadata']),
      instancePolicy: stringValue(json['instancePolicy']) ?? 'single',
      maxInstances: _integer(json['maxInstances']),
      maturity: stringValue(json['maturity']),
      lastDiscoveredAt: stringValue(json['lastDiscoveredAt']) ?? '',
      createdAt: stringValue(json['createdAt']) ?? '',
      updatedAt: stringValue(json['updatedAt']) ?? '',
    );
  }

  final String connectorId;
  final String runtimeTypeId;
  final String? implementationType;
  final String displayName;
  final String? description;
  final bool present;
  final bool available;
  final String? reason;
  final bool recommended;
  final int? recommendationRank;
  final Object? discovery;
  final RuntimeConfigDescriptor? configSchema;
  final Object? schema;
  final Object? uiSchema;
  final Map<String, dynamic> defaults;
  final Map<String, bool> capabilities;
  final Object? metadata;
  final String instancePolicy;
  final int? maxInstances;
  final String? maturity;
  final String lastDiscoveredAt;
  final String createdAt;
  final String updatedAt;

  String get id => runtimeTypeId;

  RuntimeConfigSchema get configurationSchema {
    final value = configSchema?.schemaMap ?? asJsonMap(schema);
    if (value.isEmpty) {
      throw const RuntimeConfigSchemaException('Agent 配置格式无效');
    }
    return RuntimeConfigSchema(
      schema: value,
      uiSchema: _map(configSchema?.uiSchema ?? uiSchema),
      defaults: configSchema?.defaults ?? defaults,
    );
  }
}

class RuntimeTypeListResponse {
  const RuntimeTypeListResponse({
    required this.connectorId,
    required this.runtimeTypes,
    required this.serverTime,
  });

  factory RuntimeTypeListResponse.fromJson(Map<String, dynamic> json) {
    return RuntimeTypeListResponse(
      connectorId: stringValue(json['connectorId']) ?? '',
      runtimeTypes: asJsonList(json['runtimeTypes'])
          .map(asJsonMap)
          .map(RuntimeTypeDescriptor.fromJson)
          .where((item) => item.runtimeTypeId.isNotEmpty)
          .toList(growable: false),
      serverTime: stringValue(json['serverTime']) ?? '',
    );
  }

  final String connectorId;
  final List<RuntimeTypeDescriptor> runtimeTypes;
  final String serverTime;
}

class RuntimeInventory {
  const RuntimeInventory({required this.types, required this.instances});

  final List<RuntimeTypeDescriptor> types;
  final List<DashboardRuntime> instances;

  List<DashboardRuntime> get configuredInstances {
    return instances.where((item) => item.configured).toList(growable: false);
  }

  DashboardRuntime? reconfigurableInstance(RuntimeTypeDescriptor type) {
    for (final instance in instances) {
      if (instance.runtimeKind == type.runtimeTypeId && !instance.configured) {
        return instance;
      }
    }
    return null;
  }

  bool canAdd(RuntimeTypeDescriptor type) {
    final hasSchema =
        type.configSchema != null || asJsonMap(type.schema).isNotEmpty;
    if (!type.present || !hasSchema) return false;
    if (reconfigurableInstance(type) != null) return true;
    final count = instances
        .where((item) => item.runtimeKind == type.runtimeTypeId)
        .length;
    if (type.instancePolicy == 'single' && count >= 1) return false;
    if (!const <String>{'single', 'multiple'}.contains(type.instancePolicy)) {
      return false;
    }
    return type.maxInstances == null || count < type.maxInstances!;
  }

  List<RuntimeTypeDescriptor> get addableTypes {
    final result = types.where(canAdd).toList(growable: true);
    result.sort((left, right) {
      if (left.recommended != right.recommended) {
        return left.recommended ? -1 : 1;
      }
      final rank = (left.recommendationRank ?? 1 << 30).compareTo(
        right.recommendationRank ?? 1 << 30,
      );
      return rank == 0 ? left.displayName.compareTo(right.displayName) : rank;
    });
    return result;
  }
}

class RuntimeConfigOption {
  const RuntimeConfigOption(this.value);

  final Object? value;

  String get id => _jsonKey(value);
  String get title => displayString(value);

  @override
  bool operator ==(Object other) {
    return other is RuntimeConfigOption &&
        _jsonKey(value) == _jsonKey(other.value);
  }

  @override
  int get hashCode => _jsonKey(value).hashCode;
}

enum RuntimeConfigFieldKind {
  text,
  boolean,
  number,
  choice,
  keyValue,
  modelGateway,
  customModels,
  json,
}

class RuntimeConfigField {
  const RuntimeConfigField({
    required this.id,
    required this.title,
    required this.description,
    required this.isRequired,
    required this.defaultValue,
    required this.kind,
    required this.schema,
    required this.component,
    required this.secure,
    required this.minLength,
    required this.maxLength,
    required this.integer,
    required this.minimum,
    required this.maximum,
    required this.options,
  });

  final String id;
  final String title;
  final String? description;
  final bool isRequired;
  final Object? defaultValue;
  final RuntimeConfigFieldKind kind;
  final Map<String, dynamic> schema;
  final String? component;
  final bool secure;
  final int? minLength;
  final int? maxLength;
  final bool integer;
  final num? minimum;
  final num? maximum;
  final List<RuntimeConfigOption> options;

  String get displayTitle {
    if (kind == RuntimeConfigFieldKind.modelGateway && isRequired) {
      return '模型 Gateway';
    }
    return switch (kind) {
      RuntimeConfigFieldKind.modelGateway => '模型 Gateway（可选）',
      RuntimeConfigFieldKind.customModels => '自定义模型（可选）',
      RuntimeConfigFieldKind.keyValue => '环境变量（可选）',
      _ => title,
    };
  }

  String? get displayDescription {
    if (kind == RuntimeConfigFieldKind.modelGateway && isRequired) {
      return '新 Codex 实例必须使用模型 Gateway，请填写 Gateway 地址和 API Key。';
    }
    if (description != null && description!.trim().isNotEmpty) {
      return description;
    }
    return switch (kind) {
      RuntimeConfigFieldKind.modelGateway =>
        '让这个 Runtime 通过兼容的自定义 Gateway 发送模型请求。两个字段都留空时，继续使用 Runtime 默认的模型地址和认证。',
      RuntimeConfigFieldKind.customModels => '手动添加要显示在模型选择器里的模型，以及每个模型可用的推理强度。',
      RuntimeConfigFieldKind.keyValue => '启动这个 Runtime 时追加或覆盖的环境变量。',
      _ => null,
    };
  }

  List<String> get gatewayProtocols {
    final properties =
        _objectMap(schema, 'properties') ?? const <String, dynamic>{};
    final protocol = _objectMap(properties, 'protocol');
    if (protocol == null) return const <String>[];
    return _objectList(
          protocol,
          'enum',
        )?.map(_string).whereType<String>().toList(growable: false) ??
        const <String>[];
  }
}

class RuntimeConfigSchemaException implements Exception {
  const RuntimeConfigSchemaException(this.message);
  final String message;
  @override
  String toString() => message;
}

class RuntimeConfigSchema {
  RuntimeConfigSchema({
    required Map<String, dynamic> schema,
    required Map<String, dynamic> uiSchema,
    Map<String, dynamic> defaults = const <String, dynamic>{},
    bool requiresNamedInstance = false,
  }) : defaults = _cloneMap(defaults),
       source = _cloneMap(schema),
       uiSource = _cloneMap(uiSchema),
       fields = _buildFields(
         schema,
         uiSchema,
         requiresNamedInstance: requiresNamedInstance,
       ) {
    final properties =
        _objectMap(schema, 'properties') ?? const <String, dynamic>{};
    final named = _stringList(
      uiSchema['requiredForNamedInstance'],
    ).where(properties.containsKey).toSet();
    namedRequiredFields = Set<String>.unmodifiable(named);
  }

  static List<RuntimeConfigField> _buildFields(
    Map<String, dynamic> schema,
    Map<String, dynamic> uiSchema, {
    required bool requiresNamedInstance,
  }) {
    final properties = _objectMap(schema, 'properties');
    if (properties == null) {
      throw const RuntimeConfigSchemaException('Agent 配置格式无效');
    }
    final named = _stringList(
      uiSchema['requiredForNamedInstance'],
    ).where(properties.containsKey).toSet();
    final required = <String>{
      ..._stringList(schema['required']),
      if (requiresNamedInstance) ...named,
    };
    final preferred = _stringList(uiSchema['order']);
    final remaining =
        properties.keys
            .where((key) => !preferred.contains(key))
            .toList(growable: false)
          ..sort();
    final ordered = <String>[
      ...preferred.where(properties.containsKey),
      ...remaining,
    ];

    final result = <RuntimeConfigField>[];
    for (final name in ordered) {
      final fieldSchema = _objectMap(properties, name);
      if (fieldSchema == null) {
        throw const RuntimeConfigSchemaException('Agent 配置格式无效');
      }
      final uiField = _objectMap(uiSchema, name) ?? const <String, dynamic>{};
      final component = _string(uiField['component']);
      final options =
          _objectList(
            fieldSchema,
            'enum',
          )?.map(RuntimeConfigOption.new).toList(growable: false) ??
          const <RuntimeConfigOption>[];

      late final RuntimeConfigFieldKind kind;
      if (component == 'modelGateway') {
        kind = RuntimeConfigFieldKind.modelGateway;
      } else if (component == 'customModels') {
        kind = RuntimeConfigFieldKind.customModels;
      } else if (options.isNotEmpty) {
        kind = RuntimeConfigFieldKind.choice;
      } else {
        final type = _string(fieldSchema['type']);
        if (type == 'string') {
          kind = RuntimeConfigFieldKind.text;
        } else if (type == 'boolean') {
          kind = RuntimeConfigFieldKind.boolean;
        } else if (type == 'integer' || type == 'number') {
          kind = RuntimeConfigFieldKind.number;
        } else if (type == 'object' &&
            (component == 'keyValue' ||
                fieldSchema.containsKey('additionalProperties'))) {
          kind = RuntimeConfigFieldKind.keyValue;
        } else {
          kind = RuntimeConfigFieldKind.json;
        }
      }
      result.add(
        RuntimeConfigField(
          id: name,
          title: _objectString(fieldSchema, 'title') ?? name,
          description: _objectString(fieldSchema, 'description'),
          isRequired: required.contains(name),
          defaultValue: _cloneJson(fieldSchema['default']),
          kind: kind,
          schema: fieldSchema,
          component: component,
          secure: component == 'password' || component == 'secure',
          minLength: _integer(fieldSchema['minLength']),
          maxLength: _integer(fieldSchema['maxLength']),
          integer: _string(fieldSchema['type']) == 'integer',
          minimum: _number(fieldSchema['minimum']),
          maximum: _number(fieldSchema['maximum']),
          options: options,
        ),
      );
    }
    return List<RuntimeConfigField>.unmodifiable(result);
  }

  final List<RuntimeConfigField> fields;
  final Map<String, dynamic> defaults;
  final Map<String, dynamic> source;
  final Map<String, dynamic> uiSource;
  late final Set<String> namedRequiredFields;

  RuntimeConfigSchema forNamedInstance() {
    return RuntimeConfigSchema(
      schema: source,
      uiSchema: uiSource,
      defaults: defaults,
      requiresNamedInstance: true,
    );
  }

  Map<String, dynamic> initialValues(Object? config) {
    final values = <String, dynamic>{
      ..._cloneMap(defaults),
      ..._cloneMap(_map(config)),
    };
    for (final field in fields) {
      if (!values.containsKey(field.id) || values[field.id] == null) {
        if (field.defaultValue != null) {
          values[field.id] = _cloneJson(field.defaultValue);
        }
      }
    }
    return values;
  }
}

List<String> _stringList(Object? value) {
  return _list(value).map(_string).whereType<String>().toList(growable: false);
}

class RuntimeGatewayDraft {
  RuntimeGatewayDraft({
    this.baseUrl = '',
    this.apiKey = '',
    this.protocolValue = '',
  });

  String baseUrl;
  String apiKey;
  String protocolValue;
}

class RuntimeEnvironmentRow {
  RuntimeEnvironmentRow({
    String? id,
    this.key = '',
    this.value = '',
    this.removesInherited = false,
  }) : id = id ?? RuntimeConfigDraft.nextRowId();

  final String id;
  String key;
  String value;
  bool removesInherited;
}

class RuntimeEffortRow {
  RuntimeEffortRow({String? id, this.effortId = '', this.displayName = ''})
    : id = id ?? RuntimeConfigDraft.nextRowId();

  final String id;
  String effortId;
  String displayName;
}

class RuntimeCustomModelRow {
  RuntimeCustomModelRow({
    String? id,
    this.modelId = '',
    this.displayName = '',
    List<RuntimeEffortRow>? efforts,
  }) : id = id ?? RuntimeConfigDraft.nextRowId(),
       efforts = efforts ?? <RuntimeEffortRow>[];

  final String id;
  String modelId;
  String displayName;
  final List<RuntimeEffortRow> efforts;
}

class RuntimeConfigDraft extends ChangeNotifier {
  RuntimeConfigDraft({
    required this.schema,
    Object? config,
    Map<String, RuntimeSecretField>? secretFields,
  }) : secretFields = Map<String, RuntimeSecretField>.unmodifiable(
         secretFields ?? const <String, RuntimeSecretField>{},
       ) {
    final initial = schema.initialValues(config);
    original = _cloneMap(initial);
    base = _cloneMap(initial);
    _load(initial);
    _initialSnapshot = _snapshot();
  }

  static int _rowCounter = 0;

  static String nextRowId() {
    _rowCounter += 1;
    return 'runtime-row-$_rowCounter';
  }

  final RuntimeConfigSchema schema;
  final Map<String, RuntimeSecretField> secretFields;
  final Map<String, String> textValues = <String, String>{};
  final Map<String, bool> boolValues = <String, bool>{};
  final Map<String, Object?> choiceValues = <String, Object?>{};
  final Map<String, RuntimeGatewayDraft> gateways =
      <String, RuntimeGatewayDraft>{};
  final Map<String, List<RuntimeEnvironmentRow>> environments =
      <String, List<RuntimeEnvironmentRow>>{};
  final Map<String, List<RuntimeCustomModelRow>> customModels =
      <String, List<RuntimeCustomModelRow>>{};
  final Map<String, String> errors = <String, String>{};

  late Map<String, dynamic> original;
  late Map<String, dynamic> base;
  late String _initialSnapshot;

  bool get hasChanges => _snapshot() != _initialSnapshot;

  String _snapshot() {
    return _jsonKey(<String, dynamic>{
      'base': base,
      'text': textValues,
      'booleans': boolValues,
      'choices': choiceValues,
      'gateways': <String, dynamic>{
        for (final entry in gateways.entries)
          entry.key: <String, dynamic>{
            'baseUrl': entry.value.baseUrl,
            'apiKey': entry.value.apiKey,
            'protocol': entry.value.protocolValue,
          },
      },
      'environments': <String, dynamic>{
        for (final entry in environments.entries)
          entry.key: entry.value
              .map((row) => <dynamic>[row.key, row.value, row.removesInherited])
              .toList(growable: false),
      },
      'models': <String, dynamic>{
        for (final entry in customModels.entries)
          entry.key: entry.value
              .map(
                (row) => <dynamic>[
                  row.modelId,
                  row.displayName,
                  row.efforts
                      .map(
                        (effort) => <dynamic>[
                          effort.effortId,
                          effort.displayName,
                        ],
                      )
                      .toList(growable: false),
                ],
              )
              .toList(growable: false),
      },
    });
  }

  void _load(Map<String, dynamic> values) {
    textValues.clear();
    boolValues.clear();
    choiceValues.clear();
    gateways.clear();
    environments.clear();
    customModels.clear();
    for (final field in schema.fields) {
      final value = values[field.id];
      switch (field.kind) {
        case RuntimeConfigFieldKind.text:
        case RuntimeConfigFieldKind.number:
          textValues[field.id] = value is String
              ? value
              : value == null
              ? ''
              : displayString(value);
        case RuntimeConfigFieldKind.boolean:
          boolValues[field.id] = value is bool ? value : false;
        case RuntimeConfigFieldKind.choice:
          choiceValues[field.id] = _cloneJson(value);
        case RuntimeConfigFieldKind.modelGateway:
          final object = _map(value);
          gateways[field.id] = RuntimeGatewayDraft(
            baseUrl: _string(object['baseUrl']) ?? '',
            apiKey: _string(object['apiKey']) ?? '',
            protocolValue: _string(object['protocol']) ?? '',
          );
        case RuntimeConfigFieldKind.keyValue:
          final object = _map(value);
          final keys = object.keys.toList(growable: false)..sort();
          environments[field.id] = keys
              .map(
                (key) => RuntimeEnvironmentRow(
                  key: key,
                  value: object[key] == null ? '' : displayString(object[key]),
                  removesInherited: object[key] == null,
                ),
              )
              .toList(growable: true);
        case RuntimeConfigFieldKind.customModels:
          customModels[field.id] = _list(value)
              .map((item) {
                final object = _map(item);
                return RuntimeCustomModelRow(
                  modelId: _string(object['modelId']) ?? '',
                  displayName: _string(object['displayName']) ?? '',
                  efforts: _list(object['efforts'])
                      .map((effort) {
                        final effortMap = _map(effort);
                        return RuntimeEffortRow(
                          effortId: _string(effortMap['effortId']) ?? '',
                          displayName: _string(effortMap['displayName']) ?? '',
                        );
                      })
                      .toList(growable: true),
                );
              })
              .toList(growable: true);
        case RuntimeConfigFieldKind.json:
          textValues[field.id] = value == null
              ? ''
              : const JsonEncoder.withIndent('  ').convert(value);
      }
    }
  }

  RuntimeSecretField? storedSecret(String path) {
    final field = secretFields[path];
    return field?.isSet == true ? field : null;
  }

  RuntimeSecretField? storedGatewayKey(String fieldId) {
    return storedSecret('$fieldId.apiKey');
  }

  void resetDefaults() {
    final values = schema.initialValues(null);
    for (final fieldName in schema.namedRequiredFields) {
      if (schema.fields.any(
        (field) => field.id == fieldName && field.isRequired,
      )) {
        if (original.containsKey(fieldName)) {
          values[fieldName] = _cloneJson(original[fieldName]);
        }
      }
    }
    base = _cloneMap(values);
    errors.clear();
    _load(values);
    notifyListeners();
  }

  void removeEnvironmentRow(String fieldId, String rowId) {
    environments[fieldId]?.removeWhere((row) => row.id == rowId);
    notifyListeners();
  }

  void removeCustomModel(String fieldId, String rowId) {
    customModels[fieldId]?.removeWhere((row) => row.id == rowId);
    notifyListeners();
  }

  void setText(String fieldId, String value) {
    textValues[fieldId] = value;
    notifyListeners();
  }

  void setBoolean(String fieldId, bool value) {
    boolValues[fieldId] = value;
    notifyListeners();
  }

  void setChoice(String fieldId, Object? value) {
    choiceValues[fieldId] = _cloneJson(value);
    notifyListeners();
  }

  void setGateway(
    String fieldId, {
    String? baseUrl,
    String? apiKey,
    String? protocolValue,
  }) {
    final draft = gateways.putIfAbsent(fieldId, RuntimeGatewayDraft.new);
    if (baseUrl != null) draft.baseUrl = baseUrl;
    if (apiKey != null) draft.apiKey = apiKey;
    if (protocolValue != null) draft.protocolValue = protocolValue;
    notifyListeners();
  }

  void addEnvironmentRow(String fieldId) {
    environments
        .putIfAbsent(fieldId, () => <RuntimeEnvironmentRow>[])
        .add(RuntimeEnvironmentRow());
    notifyListeners();
  }

  void addCustomModel(String fieldId) {
    customModels
        .putIfAbsent(fieldId, () => <RuntimeCustomModelRow>[])
        .add(RuntimeCustomModelRow());
    notifyListeners();
  }

  void notifyDraftChanged() {
    notifyListeners();
  }

  Map<String, dynamic>? buildConfig() {
    final result = _cloneMap(base);
    errors.clear();
    for (final field in schema.fields) {
      var keptSecret = false;
      var validationSchema = field.schema;
      switch (field.kind) {
        case RuntimeConfigFieldKind.text:
          final value = textValues[field.id] ?? '';
          if (value.isEmpty && storedSecret(field.id) != null) {
            result[field.id] = '';
            keptSecret = true;
          } else if (value.isEmpty && !field.isRequired) {
            result.remove(field.id);
          } else {
            result[field.id] = value;
          }
        case RuntimeConfigFieldKind.boolean:
          result[field.id] = boolValues[field.id] ?? false;
        case RuntimeConfigFieldKind.choice:
          final value = choiceValues[field.id];
          if (value == null) {
            result.remove(field.id);
          } else {
            result[field.id] = _cloneJson(value);
          }
        case RuntimeConfigFieldKind.number:
          final raw = (textValues[field.id] ?? '').trim();
          if (raw.isEmpty) {
            result.remove(field.id);
          } else {
            final number = num.tryParse(raw);
            if (number == null || !number.isFinite) {
              errors[field.id] = '请输入有效数字。';
            } else if (field.integer && number != number.roundToDouble()) {
              errors[field.id] = '请输入整数。';
            } else {
              result[field.id] = number;
            }
          }
        case RuntimeConfigFieldKind.modelGateway:
          final draft = gateways[field.id] ?? RuntimeGatewayDraft();
          if (draft.baseUrl.isEmpty && draft.apiKey.isEmpty) {
            result.remove(field.id);
          } else {
            final object = <String, dynamic>{
              ..._cloneMap(_map(base[field.id])),
              'baseUrl': draft.baseUrl,
            };
            object.remove('apiKey');
            if (draft.apiKey.isNotEmpty) {
              object['apiKey'] = draft.apiKey;
            } else if (storedGatewayKey(field.id) != null) {
              final previousUrl = _string(_map(original[field.id])['baseUrl']);
              if (_sameOrigin(draft.baseUrl, previousUrl)) {
                keptSecret = true;
                final required = _objectList(field.schema, 'required')
                    ?.where((item) => item != 'apiKey')
                    .map((item) => item)
                    .toList(growable: false);
                if (required != null) {
                  validationSchema = <String, dynamic>{
                    ...field.schema,
                    'required': required,
                  };
                }
              } else {
                errors[field.id] = '地址已变更，请重新填写 API Key。';
              }
            }
            if (field.gatewayProtocols.isNotEmpty) {
              if (draft.protocolValue.isEmpty) {
                object.remove('protocol');
              } else {
                object['protocol'] = draft.protocolValue;
              }
            }
            result[field.id] = object;
          }
        case RuntimeConfigFieldKind.keyValue:
          final values = <String, dynamic>{};
          for (final row
              in environments[field.id] ?? const <RuntimeEnvironmentRow>[]) {
            final key = row.key.trim();
            if (key.isEmpty) continue;
            if (values.containsKey(key)) {
              errors[field.id] = '变量名称不能重复。';
            }
            values[key] = row.removesInherited ? null : row.value;
          }
          result[field.id] = values;
        case RuntimeConfigFieldKind.customModels:
          final seen = <String>{};
          final rows = <Map<String, dynamic>>[];
          for (final row
              in customModels[field.id] ?? const <RuntimeCustomModelRow>[]) {
            final modelId = row.modelId.trim();
            final name = row.displayName.trim();
            final effortIds = <String>{};
            final efforts = <Map<String, dynamic>>[];
            for (final effort in row.efforts) {
              final id = effort.effortId.trim();
              final title = effort.displayName.trim();
              if (id.isEmpty && title.isEmpty) continue;
              if (!effortIds.add(id)) {
                errors[field.id] = '同一模型下的推理强度 ID 不能重复。';
              }
              efforts.add(<String, dynamic>{
                'effortId': id,
                'displayName': title,
              });
            }
            if (modelId.isEmpty && name.isEmpty && efforts.isEmpty) continue;
            if (!seen.add(modelId)) {
              errors[field.id] = '模型 ID 不能重复。';
            }
            rows.add(<String, dynamic>{
              'modelId': modelId,
              'displayName': name,
              if (efforts.isNotEmpty) 'efforts': efforts,
            });
          }
          result[field.id] = rows;
        case RuntimeConfigFieldKind.json:
          final text = (textValues[field.id] ?? '').trim();
          if (text.isEmpty) {
            result.remove(field.id);
          } else {
            try {
              result[field.id] = jsonDecode(text);
            } on FormatException {
              errors[field.id] = '请输入有效的 JSON。';
            }
          }
      }

      if (!errors.containsKey(field.id) &&
          !(keptSecret && field.kind != RuntimeConfigFieldKind.modelGateway)) {
        final value = result[field.id];
        if (value != null) {
          final validationError = RuntimeConfigValidation.error(
            value,
            validationSchema,
          );
          if (validationError != null) errors[field.id] = validationError;
        } else if (field.isRequired) {
          errors[field.id] = '此字段为必填项。';
        }
      }
    }
    notifyListeners();
    if (errors.isNotEmpty) return null;
    return result;
  }

  static bool _sameOrigin(String? left, String? right) {
    String? origin(String? value) {
      final uri = Uri.tryParse(value?.trim() ?? '');
      if (uri == null ||
          !uri.hasScheme ||
          uri.host.isEmpty ||
          !const <String>{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
        return null;
      }
      final scheme = uri.scheme.toLowerCase();
      final port = uri.hasPort
          ? uri.port
          : scheme == 'https'
          ? 443
          : 80;
      return '$scheme://${uri.host.toLowerCase()}:$port';
    }

    final leftOrigin = origin(left);
    final rightOrigin = origin(right);
    return leftOrigin != null && leftOrigin == rightOrigin;
  }
}

abstract final class RuntimeConfigValidation {
  static String? error(Object? value, Map<String, dynamic> schema) {
    for (final combinator in const <String>['anyOf', 'oneOf']) {
      final alternatives = _objectList(schema, combinator);
      if (alternatives != null) {
        final matches = alternatives
            .where((alternative) => error(value, _map(alternative)) == null)
            .length;
        if (matches == 0 || (combinator == 'oneOf' && matches != 1)) {
          return '值的类型或格式不受支持。';
        }
      }
    }
    final rawType = schema['type'];
    final types = rawType is List
        ? _stringList(rawType)
        : rawType is String
        ? <String>[rawType]
        : const <String>[];
    if (types.isNotEmpty && !types.any((type) => _matchesType(value, type))) {
      return '值的类型或格式不受支持。';
    }
    final options = _objectList(schema, 'enum');
    if (options != null &&
        !options.any((option) => _jsonKey(option) == _jsonKey(value))) {
      return '请选择可用选项。';
    }
    if (value is String) {
      final count = value.runes.length;
      final minLength = _number(schema['minLength']);
      final maxLength = _number(schema['maxLength']);
      if (minLength != null && count < minLength) return '此字段为必填项。';
      if (maxLength != null && count > maxLength) return '内容过长。';
      final pattern = _string(schema['pattern']);
      if (pattern != null) {
        try {
          if (!RegExp(pattern).hasMatch(value)) {
            return '请输入符合格式要求的内容。';
          }
        } on FormatException {
          // A malformed schema must not block saving an otherwise valid value.
        }
      }
    } else if (value is num) {
      final minimum = _number(schema['minimum']);
      final maximum = _number(schema['maximum']);
      if (!value.isFinite ||
          (minimum != null && value < minimum) ||
          (maximum != null && value > maximum)) {
        return '数字超出允许范围。';
      }
    } else if (value is List) {
      final minItems = _number(schema['minItems']);
      final maxItems = _number(schema['maxItems']);
      if ((minItems != null && value.length < minItems) ||
          (maxItems != null && value.length > maxItems)) {
        return '列表数量不符合要求。';
      }
      if (schema['uniqueItems'] == true &&
          value.map(_jsonKey).toSet().length != value.length) {
        return '列表项不能重复。';
      }
      final itemSchema = _objectMap(schema, 'items');
      if (itemSchema != null) {
        for (final item in value) {
          final message = error(item, itemSchema);
          if (message != null) return message;
        }
      }
    } else if (value is Map) {
      final object = _map(value);
      final properties =
          _objectMap(schema, 'properties') ?? const <String, dynamic>{};
      for (final key in _stringList(schema['required'])) {
        if (!object.containsKey(key)) {
          return '请填写分组内的所有必填项。';
        }
      }
      final propertyNames = _objectMap(schema, 'propertyNames');
      final additionalProperties = schema['additionalProperties'];
      for (final entry in object.entries) {
        if (propertyNames != null) {
          final issue = error(entry.key, propertyNames);
          if (issue != null) return issue;
        }
        final property = _objectMap(properties, entry.key);
        if (property != null) {
          final issue = error(entry.value, property);
          if (issue != null) return issue;
        } else if (additionalProperties == false) {
          return '配置包含不支持的字段。';
        } else if (additionalProperties is Map) {
          final issue = error(entry.value, _map(additionalProperties));
          if (issue != null) return issue;
        }
      }
    }
    return null;
  }

  static bool _matchesType(Object? value, String type) {
    return switch (type) {
      'string' => value is String,
      'boolean' => value is bool,
      'object' => value is Map,
      'array' => value is List,
      'null' => value == null,
      'integer' => value is num && value.isFinite && value == value.round(),
      'number' => value is num,
      _ => false,
    };
  }
}

String protocolLabel(String value) {
  return switch (value) {
    'openai_responses' => 'OpenAI Responses',
    'openai_chat' => 'OpenAI Chat Completions',
    'anthropic' => 'Anthropic Messages',
    _ => value,
  };
}

String? runtimeMaturityBadge(String? maturity) {
  return switch (maturity) {
    'beta' => 'Beta',
    'experimental' => 'Experimental',
    _ => null,
  };
}

String runtimeStatusDisplayName(String status) {
  return switch (status) {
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
