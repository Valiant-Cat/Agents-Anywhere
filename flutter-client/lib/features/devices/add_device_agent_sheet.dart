import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/runtime_config.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/app_symbol.dart';
import 'runtime_configuration_sheet.dart';

Future<void> showAddDeviceAgentSheet(
  BuildContext context, {
  required AppController app,
  required DashboardConnector connector,
  RuntimeInventory? inventory,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.9,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: AddDeviceAgentSheet(
          app: app,
          connector: connector,
          initialInventory: inventory,
        ),
      ),
    ),
  );
}

class AddDeviceAgentSheet extends StatefulWidget {
  const AddDeviceAgentSheet({
    super.key,
    required this.app,
    required this.connector,
    this.initialInventory,
  });

  final AppController app;
  final DashboardConnector connector;
  final RuntimeInventory? initialInventory;

  @override
  State<AddDeviceAgentSheet> createState() => _AddDeviceAgentSheetState();
}

class _AddDeviceAgentSheetState extends State<AddDeviceAgentSheet> {
  RuntimeInventory _inventory = const RuntimeInventory(
    types: [],
    instances: [],
  );
  bool _loading = false;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    if (widget.initialInventory != null) {
      _inventory = widget.initialInventory!;
    } else {
      unawaited(_refresh());
    }
  }

  Future<void> _refresh({bool discover = false}) async {
    if (_loading || !widget.connector.online) return;
    setState(() => _loading = true);
    final inventory = await widget.app.runtimeInventory(
      widget.connector.id,
      discover: discover,
    );
    if (!mounted) return;
    setState(() {
      if (inventory != null) _inventory = inventory;
      _loading = false;
    });
    if (inventory == null) _showError(widget.app.error ?? '无法读取 Agent 列表');
  }

  Future<void> _quickAdd(RuntimeTypeDescriptor type) async {
    if (_busyId != null || !widget.connector.online) return;
    setState(() => _busyId = type.id);
    final runtime = await widget.app.createRuntime(
      connectorId: widget.connector.id,
      type: type,
      config: const <String, dynamic>{},
    );
    if (!mounted) return;
    setState(() => _busyId = null);
    if (runtime == null) {
      _showError(widget.app.error ?? '无法添加 Agent');
      return;
    }
    await _refresh();
  }

  Future<void> _configure(RuntimeTypeDescriptor type) async {
    if (_busyId != null || !widget.connector.online) return;
    RuntimeConfigSchema schema;
    try {
      schema = type.configurationSchema.forNamedInstance();
    } on RuntimeConfigSchemaException catch (error) {
      _showError(error.message);
      return;
    }
    final added = await showRuntimeConfigurationSheet(
      context,
      displayName: type.displayName,
      allowsNaming: true,
      initialName: _suggestedName(type),
      schema: schema,
      config: <String, dynamic>{
        ...type.defaults,
        ...asJsonMap(type.configSchema?.defaults),
      },
      secretFields: const <String, RuntimeSecretField>{},
      canSave: widget.connector.online,
      onSave: (name, config) async {
        if (_busyId != null) {
          throw const AppException('请等待当前 Agent 操作完成。');
        }
        setState(() => _busyId = type.id);
        try {
          final runtime = await widget.app.createRuntime(
            connectorId: widget.connector.id,
            type: type,
            name: name,
            config: config,
            newInstance: true,
          );
          if (runtime == null) {
            throw AppException(widget.app.error ?? '无法添加 Agent');
          }
        } finally {
          if (mounted) setState(() => _busyId = null);
        }
      },
    );
    if (added && mounted) await _refresh();
  }

  String _suggestedName(RuntimeTypeDescriptor type) {
    final names = _inventory.instances
        .map((item) => item.name.toLowerCase())
        .toSet();
    var name = type.displayName;
    var suffix = 2;
    while (names.contains(name.toLowerCase())) {
      name = '${type.displayName} $suffix';
      suffix += 1;
    }
    return name;
  }

  Future<void> _showError(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('无法添加 Agent'),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('好'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final padding = MediaQuery.paddingOf(context);
    final addable = _inventory.addableTypes;
    return Scaffold(
      backgroundColor: palette.background,
      body: Column(
        children: <Widget>[
          SizedBox(height: padding.top),
          SizedBox(
            height: 44,
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 44,
                  child: _AgentRediscoveryButton(
                    loading: _loading,
                    disabled:
                        !widget.connector.online || _loading || _busyId != null,
                    onPressed: () => _refresh(discover: true),
                  ),
                ),
                const Expanded(
                  child: Text(
                    '添加 Agent',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
                SheetCloseButton(
                  disabled: _busyId != null,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + padding.bottom),
              children: <Widget>[
                if (!widget.connector.online)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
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
                            '设备或网络已离线，连接恢复后可继续。',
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
                if (_loading && _inventory.types.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      ),
                    ),
                  )
                else
                  for (final type in addable)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _AgentTypeCard(
                        type: type,
                        connected: widget.connector.online,
                        busy: _busyId != null,
                        adding: _busyId == type.id,
                        onQuickAdd: () => _quickAdd(type),
                        onConfigure: () => _configure(type),
                      ),
                    ),
                if (addable.isEmpty && !_loading)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _inventory.types.isEmpty
                          ? '尚未发现可用 Agent。在设备上安装并登录 Agent 后，重新发现即可添加。'
                          : '当前可用的 Agent 都已添加。安装其他 Agent 后，可以重新发现。',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 14,
                        height: 1.45,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgentTypeCard extends StatelessWidget {
  const _AgentTypeCard({
    required this.type,
    required this.connected,
    required this.busy,
    required this.adding,
    required this.onQuickAdd,
    required this.onConfigure,
  });

  final RuntimeTypeDescriptor type;
  final bool connected;
  final bool busy;
  final bool adding;
  final VoidCallback onQuickAdd;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final description = type.reason ?? type.description;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              SessionAgentIcon(
                runtime: type.runtimeTypeId,
                runtimeKind: type.runtimeTypeId,
                size: 24,
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  type.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              RuntimeMaturityBadge(maturity: type.maturity),
              if (type.recommended) ...<Widget>[
                const SizedBox(width: 7),
                Text(
                  '推荐',
                  style: TextStyle(color: palette.secondaryText, fontSize: 12),
                ),
              ],
            ],
          ),
          if (description != null && description.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 9),
            Text(
              description,
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: AppGlassButton(
                  title: '快速添加',
                  symbol: 'plus',
                  style: AppGlassButtonStyle.prominent,
                  isLoading: adding,
                  disabled: !connected || busy,
                  onPressed: onQuickAdd,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppGlassButton(
                  title: '配置',
                  disabled: !connected || busy,
                  onPressed: onConfigure,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AgentRediscoveryButton extends StatelessWidget {
  const _AgentRediscoveryButton({
    required this.loading,
    required this.disabled,
    required this.onPressed,
  });

  final bool loading;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: loading ? '正在刷新 Agent' : '重新发现 Agent',
      child: SizedBox(
        width: 44,
        height: 44,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: disabled ? null : onPressed,
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(strokeWidth: 1.7),
                  )
                : Opacity(
                    opacity: disabled ? 0.4 : 1,
                    child: const AppSymbol('arrow.clockwise', size: 19),
                  ),
          ),
        ),
      ),
    );
  }
}
