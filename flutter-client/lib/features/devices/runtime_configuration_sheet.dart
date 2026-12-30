import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/runtime_config.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';

Future<bool> showRuntimeConfigurationSheet(
  BuildContext context, {
  required String displayName,
  required bool allowsNaming,
  required String initialName,
  required RuntimeConfigSchema schema,
  required Object? config,
  required Map<String, RuntimeSecretField> secretFields,
  required bool canSave,
  required Future<void> Function(String name, Map<String, dynamic> config)
  onSave,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (sheetContext) {
      return FractionallySizedBox(
        heightFactor: 1,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: RuntimeConfigurationSheet(
            displayName: displayName,
            allowsNaming: allowsNaming,
            initialName: initialName,
            schema: schema,
            config: config,
            secretFields: secretFields,
            canSave: canSave,
            onSave: onSave,
          ),
        ),
      );
    },
  );
  return result == true;
}

class RuntimeConfigurationSheet extends StatefulWidget {
  const RuntimeConfigurationSheet({
    super.key,
    required this.displayName,
    required this.allowsNaming,
    required this.initialName,
    required this.schema,
    required this.config,
    required this.secretFields,
    required this.canSave,
    required this.onSave,
  });

  final String displayName;
  final bool allowsNaming;
  final String initialName;
  final RuntimeConfigSchema schema;
  final Object? config;
  final Map<String, RuntimeSecretField> secretFields;
  final bool canSave;
  final Future<void> Function(String name, Map<String, dynamic> config) onSave;

  @override
  State<RuntimeConfigurationSheet> createState() =>
      _RuntimeConfigurationSheetState();
}

class _RuntimeConfigurationSheetState extends State<RuntimeConfigurationSheet> {
  late final RuntimeConfigDraft _draft;
  late final TextEditingController _nameController;
  final ScrollController _scrollController = ScrollController();
  bool _saving = false;
  String? _saveError;
  int _resetGeneration = 0;

  @override
  void initState() {
    super.initState();
    _draft = RuntimeConfigDraft(
      schema: widget.schema,
      config: widget.config,
      secretFields: widget.secretFields,
    )..addListener(_handleDraftChanged);
    _nameController = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _draft
      ..removeListener(_handleDraftChanged)
      ..dispose();
    _nameController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleDraftChanged() {
    if (mounted) setState(() {});
  }

  bool get _hasChanges {
    return _draft.hasChanges ||
        (widget.allowsNaming &&
            _nameController.text.trim() != widget.initialName.trim());
  }

  bool get _saveDisabled {
    return _saving ||
        !widget.canSave ||
        (widget.allowsNaming && _nameController.text.trim().isEmpty);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final padding = MediaQuery.paddingOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: Scaffold(
        backgroundColor: palette.background,
        resizeToAvoidBottomInset: true,
        body: Column(
          children: <Widget>[
            SizedBox(height: padding.top),
            _ConfigurationToolbar(
              title: widget.allowsNaming
                  ? '配置 ${widget.displayName}'
                  : '配置 ${widget.displayName}',
              saving: _saving,
              saveDisabled: _saveDisabled,
              saveTitle: widget.allowsNaming ? '添加' : '保存',
              onClose: _close,
              onSave: _save,
            ),
            if (_saveError != null)
              _ConfigurationErrorBanner(
                message: _saveError!,
                onDismiss: () => setState(() => _saveError = null),
              ),
            Expanded(
              child: ListView(
                controller: _scrollController,
                padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + padding.bottom),
                children: <Widget>[
                  if (widget.allowsNaming) ...<Widget>[
                    _ConfigSection(
                      title: '实例名称',
                      child: _ConfigTextField(
                        key: ValueKey<String>(
                          'instance-name-$_resetGeneration',
                        ),
                        initialValue: _nameController.text,
                        placeholder: '运行时实例名称',
                        onChanged: (value) {
                          _nameController.value = TextEditingValue(
                            text: value,
                            selection: TextSelection.collapsed(
                              offset: value.length,
                            ),
                          );
                          setState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  for (final field in widget.schema.fields)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _RuntimeFieldEditor(
                        field: field,
                        draft: _draft,
                        resetGeneration: _resetGeneration,
                      ),
                    ),
                  if (!widget.canSave)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          AppSymbol(
                            'wifi.slash',
                            size: 14,
                            color: palette.secondaryText,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '设备已断开。修改会保留，连接恢复后可继续保存。',
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            _ResetDefaultsBar(
              disabled: _saving,
              bottomPadding: padding.bottom,
              onReset: () {
                _draft.resetDefaults();
                setState(() {
                  _resetGeneration += 1;
                  _saveError = null;
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _close() async {
    if (_saving) return;
    if (!_hasChanges) {
      if (mounted) Navigator.of(context).pop(false);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('放弃未保存的修改？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '放弃修改',
              style: TextStyle(color: Color(0xFFFF3B30)),
            ),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop(false);
  }

  Future<void> _save() async {
    if (_saveDisabled) return;
    final name = _nameController.text.trim();
    if (widget.allowsNaming && name.isEmpty) return;
    final config = _draft.buildConfig();
    if (config == null) {
      final firstIndex = widget.schema.fields.indexWhere(
        (field) => _draft.errors.containsKey(field.id),
      );
      if (firstIndex >= 0 && _scrollController.hasClients) {
        final approximateOffset =
            (firstIndex + (widget.allowsNaming ? 1 : 0)) * 132.0;
        await _scrollController.animateTo(
          approximateOffset.clamp(
            0,
            _scrollController.position.maxScrollExtent,
          ),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave(name, config);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = error is AppException ? error.message : '保存失败：$error';
        });
      }
    }
  }
}

class _ConfigurationToolbar extends StatelessWidget {
  const _ConfigurationToolbar({
    required this.title,
    required this.saving,
    required this.saveDisabled,
    required this.saveTitle,
    required this.onClose,
    required this.onSave,
  });

  final String title;
  final bool saving;
  final bool saveDisabled;
  final String saveTitle;
  final VoidCallback onClose;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 44,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 44,
            child: SheetCloseButton(disabled: saving, onPressed: onClose),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          SizedBox(
            width: 64,
            child: TextButton(
              onPressed: saveDisabled ? null : onSave,
              style: TextButton.styleFrom(
                foregroundColor: palette.foreground,
                disabledForegroundColor: palette.tertiaryText,
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: saving
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    )
                  : Text(
                      saveTitle,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfigurationErrorBanner extends StatelessWidget {
  const _ConfigurationErrorBanner({
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: palette.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onDismiss,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppSymbol(
                  'exclamationmark.circle',
                  size: 18,
                  color: palette.danger,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      color: palette.danger,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConfigSection extends StatelessWidget {
  const _ConfigSection({
    required this.child,
    this.title,
    this.description,
    this.error,
  });

  final Widget child;
  final String? title;
  final String? description;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title != null) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 7),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title!,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        DecoratedBox(
          decoration: BoxDecoration(
            color: palette.groupedFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.stroke),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: child,
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppSymbol(
                  'exclamationmark.circle',
                  size: 14,
                  color: palette.danger,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: palette.danger,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (description != null && description!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
            child: Text(
              description!,
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 13,
                height: 1.38,
              ),
            ),
          ),
      ],
    );
  }
}

class _RuntimeFieldEditor extends StatelessWidget {
  const _RuntimeFieldEditor({
    required this.field,
    required this.draft,
    required this.resetGeneration,
  });

  final RuntimeConfigField field;
  final RuntimeConfigDraft draft;
  final int resetGeneration;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final title = '${field.displayTitle}${field.isRequired ? ' *' : ''}';
    if (field.kind == RuntimeConfigFieldKind.boolean) {
      return _ConfigSection(
        description: field.displayDescription,
        error: draft.errors[field.id],
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                field.displayTitle,
                style: const TextStyle(fontSize: 16),
              ),
            ),
            Switch.adaptive(
              value: draft.boolValues[field.id] ?? false,
              activeTrackColor: palette.positive,
              onChanged: (value) => draft.setBoolean(field.id, value),
            ),
          ],
        ),
      );
    }
    return _ConfigSection(
      title: title,
      description: field.displayDescription,
      error: draft.errors[field.id],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: switch (field.kind) {
          RuntimeConfigFieldKind.text => _SecretOrPlainField(
            field: field,
            draft: draft,
            resetGeneration: resetGeneration,
          ),
          RuntimeConfigFieldKind.number => _ConfigTextField(
            key: ValueKey<String>('number-${field.id}-$resetGeneration'),
            initialValue: draft.textValues[field.id] ?? '',
            placeholder: field.displayTitle,
            keyboardType: TextInputType.numberWithOptions(
              decimal: !field.integer,
              signed: true,
            ),
            onChanged: (value) => draft.setText(field.id, value),
          ),
          RuntimeConfigFieldKind.choice => _ChoiceEditor(
            field: field,
            draft: draft,
          ),
          RuntimeConfigFieldKind.modelGateway => _GatewayEditor(
            field: field,
            draft: draft,
            resetGeneration: resetGeneration,
          ),
          RuntimeConfigFieldKind.keyValue => _EnvironmentEditor(
            field: field,
            draft: draft,
          ),
          RuntimeConfigFieldKind.customModels => _CustomModelsEditor(
            field: field,
            draft: draft,
          ),
          RuntimeConfigFieldKind.json => _ConfigTextField(
            key: ValueKey<String>('json-${field.id}-$resetGeneration'),
            initialValue: draft.textValues[field.id] ?? '',
            placeholder: '{}',
            maxLines: 9,
            monospaced: true,
            onChanged: (value) => draft.setText(field.id, value),
          ),
          RuntimeConfigFieldKind.boolean => const SizedBox.shrink(),
        },
      ),
    );
  }
}

class _SecretOrPlainField extends StatefulWidget {
  const _SecretOrPlainField({
    required this.field,
    required this.draft,
    required this.resetGeneration,
  });

  final RuntimeConfigField field;
  final RuntimeConfigDraft draft;
  final int resetGeneration;

  @override
  State<_SecretOrPlainField> createState() => _SecretOrPlainFieldState();
}

class _SecretOrPlainFieldState extends State<_SecretOrPlainField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    final stored = widget.draft.storedSecret(field.id);
    final placeholder = stored?.hint?.trim().isNotEmpty == true
        ? stored!.hint!
        : field.defaultValue is String &&
              (field.defaultValue! as String).isNotEmpty
        ? field.defaultValue! as String
        : field.displayTitle;
    final input = _ConfigTextField(
      key: ValueKey<String>('text-${field.id}-${widget.resetGeneration}'),
      initialValue: widget.draft.textValues[field.id] ?? '',
      placeholder: placeholder,
      secure: field.secure && !_visible,
      autocorrect: !field.secure,
      onChanged: (value) => widget.draft.setText(field.id, value),
    );
    if (!field.secure) return input;
    return Row(
      children: <Widget>[
        Expanded(child: input),
        const SizedBox(width: 6),
        SizedBox(
          width: 34,
          height: 34,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: _visible ? '隐藏密钥' : '显示密钥',
            onPressed: () => setState(() => _visible = !_visible),
            icon: AppSymbol(
              _visible ? 'eye.slash' : 'eye',
              size: 18,
              color: context.palette.secondaryText,
            ),
          ),
        ),
      ],
    );
  }
}

class _ConfigTextField extends StatelessWidget {
  const _ConfigTextField({
    super.key,
    required this.initialValue,
    required this.placeholder,
    required this.onChanged,
    this.keyboardType,
    this.maxLines = 1,
    this.secure = false,
    this.autocorrect = true,
    this.monospaced = false,
  });

  final String initialValue;
  final String placeholder;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool secure;
  final bool autocorrect;
  final bool monospaced;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TextFormField(
      initialValue: initialValue,
      obscureText: secure,
      autocorrect: autocorrect && !secure,
      enableSuggestions: autocorrect && !secure,
      textCapitalization: TextCapitalization.none,
      keyboardType: keyboardType,
      maxLines: secure ? 1 : maxLines,
      onChanged: onChanged,
      style: TextStyle(
        fontSize: 16,
        fontFamily: monospaced ? 'monospace' : null,
      ),
      decoration: InputDecoration(
        hintText: placeholder,
        hintStyle: TextStyle(color: palette.tertiaryText, fontSize: 16),
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 11),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
    );
  }
}

class _ChoiceEditor extends StatelessWidget {
  const _ChoiceEditor({required this.field, required this.draft});

  final RuntimeConfigField field;
  final RuntimeConfigDraft draft;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final selected = draft.choiceValues[field.id];
    final selectedIndex = selected == null
        ? -1
        : field.options.indexWhere(
            (option) => option == RuntimeConfigOption(selected),
          );
    return DropdownButtonHideUnderline(
      child: DropdownButton<int>(
        value: selectedIndex < 0 ? -1 : selectedIndex,
        isExpanded: true,
        icon: AppSymbol('chevron.down', size: 17, color: palette.secondaryText),
        style: TextStyle(color: palette.foreground, fontSize: 16),
        dropdownColor: palette.elevatedFill,
        items: <DropdownMenuItem<int>>[
          const DropdownMenuItem<int>(value: -1, child: Text('选择一个选项')),
          for (var index = 0; index < field.options.length; index++)
            DropdownMenuItem<int>(
              value: index,
              child: Text(field.options[index].title),
            ),
        ],
        onChanged: (index) {
          if (index == null) return;
          draft.setChoice(
            field.id,
            index < 0 ? null : field.options[index].value,
          );
        },
      ),
    );
  }
}

class _GatewayEditor extends StatelessWidget {
  const _GatewayEditor({
    required this.field,
    required this.draft,
    required this.resetGeneration,
  });

  final RuntimeConfigField field;
  final RuntimeConfigDraft draft;
  final int resetGeneration;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final gateway = draft.gateways[field.id] ?? RuntimeGatewayDraft();
    final properties = asJsonMap(field.schema['properties']);
    final urlSchema = asJsonMap(properties['baseUrl']);
    final keySchema = asJsonMap(properties['apiKey']);
    final storedKey = draft.storedGatewayKey(field.id);
    final protocols = field.gatewayProtocols;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (protocols.isNotEmpty) ...<Widget>[
          Text(
            '模型 Gateway 协议',
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: gateway.protocolValue.isEmpty ? '' : gateway.protocolValue,
              isExpanded: true,
              icon: AppSymbol(
                'chevron.down',
                size: 17,
                color: palette.secondaryText,
              ),
              style: TextStyle(color: palette.foreground, fontSize: 16),
              dropdownColor: palette.elevatedFill,
              items: <DropdownMenuItem<String>>[
                const DropdownMenuItem<String>(
                  value: '',
                  child: Text('选择一个选项'),
                ),
                for (final protocol in protocols)
                  DropdownMenuItem<String>(
                    value: protocol,
                    child: Text(protocolLabel(protocol)),
                  ),
              ],
              onChanged: (value) =>
                  draft.setGateway(field.id, protocolValue: value ?? ''),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Text(
          _schemaText(urlSchema, 'labelKey', 'Gateway 地址'),
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        _ConfigTextField(
          key: ValueKey<String>('gateway-url-${field.id}-$resetGeneration'),
          initialValue: gateway.baseUrl,
          placeholder: 'https://',
          keyboardType: TextInputType.url,
          autocorrect: false,
          onChanged: (value) => draft.setGateway(field.id, baseUrl: value),
        ),
        if (_schemaText(urlSchema, 'descriptionKey', '').isNotEmpty)
          Text(
            _schemaText(urlSchema, 'descriptionKey', ''),
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        const SizedBox(height: 14),
        Text(
          _schemaText(keySchema, 'labelKey', 'Gateway API Key'),
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        _ConfigTextField(
          key: ValueKey<String>('gateway-key-${field.id}-$resetGeneration'),
          initialValue: gateway.apiKey,
          placeholder: storedKey?.hint?.trim().isNotEmpty == true
              ? storedKey!.hint!
              : 'Gateway API Key',
          secure: true,
          autocorrect: false,
          onChanged: (value) => draft.setGateway(field.id, apiKey: value),
        ),
        Text(
          storedKey != null
              ? '已保存的 API Key（${storedKey.hint ?? '••••'}）会继续保留。'
              : _schemaText(keySchema, 'descriptionKey', ''),
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 12,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

String _schemaText(Map<String, dynamic> schema, String key, String fallback) {
  final metadata = asJsonMap(schema['metadata']);
  final i18n = asJsonMap(metadata['i18n']);
  final value = stringValue(i18n[key]);
  if (value == null || value.isEmpty || value == key) return fallback;
  return switch (value) {
    'dashboard.device.runtimeConfigComponents.modelGateway.label' =>
      '模型 Gateway（可选）',
    'dashboard.device.runtimeConfigComponents.modelGateway.description' =>
      '让这个 Runtime 通过兼容的自定义 Gateway 发送模型请求。两个字段都留空时，继续使用 Runtime 默认的模型地址和认证。',
    'dashboard.device.runtimeConfigComponents.customModels.label' =>
      '自定义模型（可选）',
    'dashboard.device.runtimeConfigComponents.customModels.description' =>
      '手动添加要显示在模型选择器里的模型，以及每个模型可用的推理强度。',
    'dashboard.device.runtimeConfigComponents.keyValue.label' => '环境变量（可选）',
    'dashboard.device.runtimeConfigComponents.keyValue.description' =>
      '启动这个 Runtime 时追加或覆盖的环境变量。',
    _ => value,
  };
}

class _EnvironmentEditor extends StatelessWidget {
  const _EnvironmentEditor({required this.field, required this.draft});

  final RuntimeConfigField field;
  final RuntimeConfigDraft draft;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final rows = draft.environments[field.id] ?? <RuntimeEnvironmentRow>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              '没有环境变量覆盖。',
              style: TextStyle(color: palette.secondaryText, fontSize: 14),
            ),
          ),
        for (var index = 0; index < rows.length; index++) ...<Widget>[
          if (index > 0) Divider(color: palette.stroke, height: 18),
          _EnvironmentRowEditor(
            key: ValueKey<String>(rows[index].id),
            row: rows[index],
            draft: draft,
            fieldId: field.id,
          ),
        ],
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => draft.addEnvironmentRow(field.id),
            icon: AppSymbol('plus', size: 16, color: palette.foreground),
            label: const Text('添加变量'),
            style: TextButton.styleFrom(
              foregroundColor: palette.foreground,
              padding: const EdgeInsets.symmetric(horizontal: 2),
            ),
          ),
        ),
      ],
    );
  }
}

class _EnvironmentRowEditor extends StatelessWidget {
  const _EnvironmentRowEditor({
    super.key,
    required this.row,
    required this.draft,
    required this.fieldId,
  });

  final RuntimeEnvironmentRow row;
  final RuntimeConfigDraft draft;
  final String fieldId;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            children: <Widget>[
              _ConfigTextField(
                initialValue: row.key,
                placeholder: '变量名称',
                autocorrect: false,
                onChanged: (value) {
                  row.key = value;
                  draft.notifyDraftChanged();
                },
              ),
              Divider(color: context.palette.stroke, height: 1),
              _ConfigTextField(
                initialValue: row.value,
                placeholder: '值',
                autocorrect: false,
                onChanged: row.removesInherited
                    ? (_) {}
                    : (value) {
                        row.value = value;
                        draft.notifyDraftChanged();
                      },
              ),
            ],
          ),
        ),
        PopupMenuButton<String>(
          tooltip: '变量操作',
          padding: EdgeInsets.zero,
          icon: AppSymbol(
            'ellipsis',
            size: 18,
            color: context.palette.secondaryText,
          ),
          onSelected: (action) {
            if (action == 'toggle') {
              row.removesInherited = !row.removesInherited;
            } else if (action == 'remove') {
              draft.removeEnvironmentRow(fieldId, row.id);
              return;
            }
            draft.notifyDraftChanged();
          },
          itemBuilder: (context) => <PopupMenuEntry<String>>[
            PopupMenuItem<String>(
              value: 'toggle',
              child: Row(
                children: <Widget>[
                  AppSymbol(
                    row.removesInherited ? 'checkmark' : 'square',
                    size: 16,
                  ),
                  const SizedBox(width: 10),
                  const Text('移除继承的变量'),
                ],
              ),
            ),
            const PopupMenuItem<String>(
              value: 'remove',
              child: Row(
                children: <Widget>[
                  AppSymbol('trash', size: 16, color: Color(0xFFFF3B30)),
                  SizedBox(width: 10),
                  Text('移除变量', style: TextStyle(color: Color(0xFFFF3B30))),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CustomModelsEditor extends StatelessWidget {
  const _CustomModelsEditor({required this.field, required this.draft});

  final RuntimeConfigField field;
  final RuntimeConfigDraft draft;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final rows = draft.customModels[field.id] ?? <RuntimeCustomModelRow>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              '没有自定义模型。',
              style: TextStyle(color: palette.secondaryText, fontSize: 14),
            ),
          ),
        for (var index = 0; index < rows.length; index++) ...<Widget>[
          if (index > 0) Divider(color: palette.stroke, height: 20),
          _CustomModelRowEditor(
            key: ValueKey<String>(rows[index].id),
            row: rows[index],
            draft: draft,
            fieldId: field.id,
          ),
        ],
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => draft.addCustomModel(field.id),
            icon: AppSymbol('plus', size: 16, color: palette.foreground),
            label: const Text('添加自定义模型'),
            style: TextButton.styleFrom(
              foregroundColor: palette.foreground,
              padding: const EdgeInsets.symmetric(horizontal: 2),
            ),
          ),
        ),
      ],
    );
  }
}

class _CustomModelRowEditor extends StatelessWidget {
  const _CustomModelRowEditor({
    super.key,
    required this.row,
    required this.draft,
    required this.fieldId,
  });

  final RuntimeCustomModelRow row;
  final RuntimeConfigDraft draft;
  final String fieldId;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Expanded(
              child: Text(
                '自定义模型',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: '移除模型',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              onPressed: () => draft.removeCustomModel(fieldId, row.id),
              icon: Icon(Icons.delete_outline, size: 18, color: palette.danger),
            ),
          ],
        ),
        _ConfigTextField(
          initialValue: row.modelId,
          placeholder: '模型 ID',
          autocorrect: false,
          onChanged: (value) {
            row.modelId = value;
            draft.notifyDraftChanged();
          },
        ),
        Divider(color: palette.stroke, height: 1),
        _ConfigTextField(
          initialValue: row.displayName,
          placeholder: '显示名称',
          onChanged: (value) {
            row.displayName = value;
            draft.notifyDraftChanged();
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            const Expanded(
              child: Text(
                '推理强度',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: '添加推理强度',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              onPressed: () {
                row.efforts.add(RuntimeEffortRow());
                draft.notifyDraftChanged();
              },
              icon: const AppSymbol('plus', size: 17),
            ),
          ],
        ),
        if (row.efforts.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '这个模型没有自定义推理强度。',
              style: TextStyle(color: palette.secondaryText, fontSize: 12),
            ),
          ),
        for (var index = 0; index < row.efforts.length; index++) ...<Widget>[
          if (index > 0) Divider(color: palette.stroke, height: 12),
          _EffortRowEditor(
            key: ValueKey<String>(row.efforts[index].id),
            effort: row.efforts[index],
            draft: draft,
            onRemove: () {
              row.efforts.removeAt(index);
              draft.notifyDraftChanged();
            },
          ),
        ],
      ],
    );
  }
}

class _EffortRowEditor extends StatelessWidget {
  const _EffortRowEditor({
    super.key,
    required this.effort,
    required this.draft,
    required this.onRemove,
  });

  final RuntimeEffortRow effort;
  final RuntimeConfigDraft draft;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            children: <Widget>[
              _ConfigTextField(
                initialValue: effort.effortId,
                placeholder: '推理强度 ID',
                autocorrect: false,
                onChanged: (value) {
                  effort.effortId = value;
                  draft.notifyDraftChanged();
                },
              ),
              Divider(color: context.palette.stroke, height: 1),
              _ConfigTextField(
                initialValue: effort.displayName,
                placeholder: '推理强度显示名称',
                onChanged: (value) {
                  effort.displayName = value;
                  draft.notifyDraftChanged();
                },
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: '移除推理强度',
          padding: EdgeInsets.zero,
          onPressed: onRemove,
          icon: Icon(
            Icons.delete_outline,
            size: 18,
            color: context.palette.danger,
          ),
        ),
      ],
    );
  }
}

class _ResetDefaultsBar extends StatelessWidget {
  const _ResetDefaultsBar({
    required this.disabled,
    required this.bottomPadding,
    required this.onReset,
  });

  final bool disabled;
  final double bottomPadding;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.elevatedFill,
        border: Border(top: BorderSide(color: palette.stroke, width: 0.7)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 12, 18, 12 + bottomPadding),
        child: Row(
          children: <Widget>[
            TextButton.icon(
              onPressed: disabled ? null : onReset,
              icon: AppSymbol(
                'arrow.counterclockwise',
                size: 16,
                color: disabled ? palette.tertiaryText : palette.foreground,
              ),
              label: const Text('恢复所有默认值'),
              style: TextButton.styleFrom(
                foregroundColor: palette.foreground,
                disabledForegroundColor: palette.tertiaryText,
                padding: const EdgeInsets.symmetric(horizontal: 2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
