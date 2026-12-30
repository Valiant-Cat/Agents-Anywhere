import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/runtime_config.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/app_symbol.dart';
import 'add_device_agent_sheet.dart';
import 'runtime_configuration_sheet.dart';

class DeviceAgentSection extends StatefulWidget {
  const DeviceAgentSection({
    super.key,
    required this.app,
    required this.connector,
    this.showsConnectionNotice = true,
  });

  final AppController app;
  final DashboardConnector connector;
  final bool showsConnectionNotice;

  @override
  State<DeviceAgentSection> createState() => _DeviceAgentSectionState();
}

class _DeviceAgentSectionState extends State<DeviceAgentSection> {
  RuntimeInventory _inventory = const RuntimeInventory(
    types: <RuntimeTypeDescriptor>[],
    instances: <DashboardRuntime>[],
  );
  bool _loading = false;
  String? _busyId;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.connector.online) {
      unawaited(_refresh());
    }
  }

  @override
  void didUpdateWidget(covariant DeviceAgentSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final connectorChanged = oldWidget.connector.id != widget.connector.id;
    final reconnected = !oldWidget.connector.online && widget.connector.online;
    if (connectorChanged) {
      _generation += 1;
      _loading = false;
      _busyId = null;
      _inventory = const RuntimeInventory(
        types: <RuntimeTypeDescriptor>[],
        instances: <DashboardRuntime>[],
      );
    }
    if ((connectorChanged || reconnected) && widget.connector.online) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    _generation += 1;
    super.dispose();
  }

  bool get _connected {
    final current =
        widget.app.dashboard.connectorById(widget.connector.id) ??
        widget.connector;
    return current.online;
  }

  Future<void> _refresh({bool discover = false}) async {
    if (!_connected || _loading) return;
    final generation = ++_generation;
    setState(() => _loading = true);
    final inventory = await widget.app.runtimeInventory(
      widget.connector.id,
      discover: discover,
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      if (inventory != null) _inventory = inventory;
      _loading = false;
    });
    if (inventory == null) {
      await _showOperationError(widget.app.error ?? '无法读取设备上的 Agent 列表。');
    }
  }

  Future<void> _configure(DashboardRuntime runtime) async {
    if (!_canChange) return;
    final schema = _schemaFor(runtime);
    if (schema == null) {
      await _showOperationError('Agent 配置格式无效');
      return;
    }
    await showRuntimeConfigurationSheet(
      context,
      displayName: runtime.sessionDisplayName,
      allowsNaming: false,
      initialName: runtime.name,
      schema: schema,
      config: runtime.config,
      secretFields: runtime.secretFields,
      canSave: _connected,
      onSave: (_, config) async {
        if (_busyId != null) {
          throw const AppException('请等待当前 Agent 操作完成。');
        }
        setState(() => _busyId = runtime.runtimeId);
        try {
          final saved = await widget.app.saveRuntimeConfig(
            connectorId: widget.connector.id,
            runtimeId: runtime.runtimeId,
            config: config,
          );
          if (saved == null) {
            throw AppException(widget.app.error ?? '无法保存 Agent 配置。');
          }
        } finally {
          if (mounted) setState(() => _busyId = null);
        }
      },
    );
  }

  Future<void> _rename(DashboardRuntime runtime) async {
    if (!_canChange) return;
    final controller = TextEditingController(text: runtime.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final value = controller.text.trim();
            return AlertDialog(
              title: const Text('重命名 Agent'),
              content: TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(labelText: '实例名称'),
                onChanged: (_) => setDialogState(() {}),
                onSubmitted: (next) {
                  if (next.trim().isNotEmpty) {
                    Navigator.of(dialogContext).pop(next);
                  }
                },
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: value.isEmpty
                      ? null
                      : () => Navigator.of(dialogContext).pop(controller.text),
                  child: const Text('保存'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    if (!mounted || name == null || name.trim().isEmpty) return;
    await _perform(runtime, () async {
      final renamed = await widget.app.renameRuntime(
        connectorId: widget.connector.id,
        runtimeId: runtime.runtimeId,
        name: name,
      );
      if (renamed == null) {
        throw AppException(widget.app.error ?? '无法重命名 Agent。');
      }
    });
  }

  Future<void> _delete(DashboardRuntime runtime) async {
    if (!_canChange) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除这个 Agent 的配置？'),
        content: Text(
          '${runtime.sessionDisplayName} 会停止并从已配置列表移除，其关联的所有会话、消息记录和附件将被永久删除。之后仍可重新配置 Runtime，本机安装会保留。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '删除配置',
              style: TextStyle(color: Color(0xFFFF3B30)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _perform(runtime, () async {
      final removed = await widget.app.deleteRuntimeConfig(
        connectorId: widget.connector.id,
        runtimeId: runtime.runtimeId,
      );
      if (removed == null) {
        throw AppException(widget.app.error ?? '无法删除 Agent 配置。');
      }
    });
  }

  Future<void> _setActive(DashboardRuntime runtime, bool active) async {
    if (!_canChange) return;
    await _perform(runtime, () async {
      final updated = await widget.app.setRuntimeActive(
        connectorId: widget.connector.id,
        runtimeId: runtime.runtimeId,
        active: active,
      );
      if (updated == null) {
        throw AppException(widget.app.error ?? '无法更新 Agent 状态。');
      }
    });
  }

  Future<void> _perform(
    DashboardRuntime runtime,
    Future<void> Function() action,
  ) async {
    if (_busyId != null) return;
    setState(() => _busyId = runtime.runtimeId);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        await _showOperationError(
          error is AppException ? error.message : '$error',
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _showAddAgents() async {
    if (!_canChange) return;
    await showAddDeviceAgentSheet(
      context,
      app: widget.app,
      connector: widget.connector,
      inventory: _inventory,
    );
    if (mounted) await _refresh();
  }

  Future<void> _showOperationError(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Agent 操作未完成'),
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

  bool get _canChange => _connected && _busyId == null;

  RuntimeConfigSchema? _schemaFor(DashboardRuntime runtime) {
    final raw = runtime.schema;
    if (raw == null || raw.isEmpty) return null;
    try {
      return RuntimeConfigSchema(
        schema: raw,
        uiSchema: runtime.uiSchema,
        defaults: runtime.defaults,
      );
    } catch (_) {
      return null;
    }
  }

  List<DashboardRuntime> get _configured {
    final fromApp = widget.app.dashboard.runtimes
        .where(
          (item) => item.connectorId == widget.connector.id && item.configured,
        )
        .toList(growable: false);
    if (fromApp.isNotEmpty) return fromApp;
    return _inventory.configuredInstances;
  }

  _RuntimeTone _tone(DashboardRuntime runtime) {
    switch (runtime.transportStatus) {
      case 'running':
        return _RuntimeTone.ok;
      case 'starting':
      case 'stopping':
        return _RuntimeTone.progress;
    }
    final error = runtime.error;
    if (error != null && error.isNotEmpty) {
      final code = stringValue(error['code']) ?? '';
      const notRunning = <String>{
        'runtime_unavailable',
        'runtime_not_started',
        'runtime_not_configured',
        'connector_offline',
      };
      return notRunning.contains(code)
          ? _RuntimeTone.warning
          : _RuntimeTone.error;
    }
    return runtime.transportStatus == 'error'
        ? _RuntimeTone.error
        : _RuntimeTone.neutral;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final connected =
        widget.app.dashboard.connectorById(widget.connector.id)?.online ??
        widget.connector.online;
    final runtimes = _configured;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 36,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Agent Runtime'.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              _RediscoveryButton(
                connected: connected,
                loading: _loading,
                disabled: !connected || _loading || _busyId != null,
                onPressed: () => _refresh(discover: true),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (widget.showsConnectionNotice && !connected)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppSymbol('wifi.slash', size: 14, color: palette.secondaryText),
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
        for (var index = 0; index < runtimes.length; index++) ...<Widget>[
          if (index > 0)
            Divider(
              height: 0.7,
              thickness: 0.7,
              color: palette.stroke,
              indent: 26,
            ),
          _RuntimeRow(
            runtime: runtimes[index],
            tone: _tone(runtimes[index]),
            busy: _busyId == runtimes[index].runtimeId,
            canChange: _connected && _busyId == null,
            onConfigure: () => _configure(runtimes[index]),
            onRename: () => _rename(runtimes[index]),
            onDelete: () => _delete(runtimes[index]),
            onActiveChanged: (active) => _setActive(runtimes[index], active),
          ),
        ],
        if (runtimes.isNotEmpty)
          Divider(
            height: 0.7,
            thickness: 0.7,
            color: palette.stroke,
            indent: 26,
          ),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _canChange ? _showAddAgents : null,
            borderRadius: BorderRadius.circular(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Opacity(
                opacity: _canChange ? 1 : 0.45,
                child: const Row(
                  children: <Widget>[
                    SizedBox(
                      width: 26,
                      child: Center(child: AppSymbol('plus', size: 14)),
                    ),
                    SizedBox(width: 2),
                    Text(
                      '添加更多 Agent',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

enum _RuntimeAction { configure, rename, delete }

enum _RuntimeTone { ok, progress, warning, error, neutral }

class _RuntimeRow extends StatelessWidget {
  const _RuntimeRow({
    required this.runtime,
    required this.tone,
    required this.busy,
    required this.canChange,
    required this.onConfigure,
    required this.onRename,
    required this.onDelete,
    required this.onActiveChanged,
  });

  final DashboardRuntime runtime;
  final _RuntimeTone tone;
  final bool busy;
  final bool canChange;
  final VoidCallback onConfigure;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final ValueChanged<bool> onActiveChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final statusColor = switch (tone) {
      _RuntimeTone.ok => palette.positive,
      _RuntimeTone.progress => palette.info,
      _RuntimeTone.warning => palette.warning,
      _RuntimeTone.error => palette.danger,
      _RuntimeTone.neutral => palette.secondaryText.withValues(alpha: 0.4),
    };
    final enabled = canChange && !busy;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: enabled ? onConfigure : null,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 26,
                        child: Center(
                          child: busy
                              ? const SizedBox(
                                  width: 13,
                                  height: 13,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.6,
                                  ),
                                )
                              : StatusDot(color: statusColor, size: 8),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Text(
                              runtime.sessionDisplayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    '${runtime.typeDisplayName} · ${runtime.statusLabel}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tone == _RuntimeTone.error
                                          ? palette.danger
                                          : palette.secondaryText,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                RuntimeMaturityBadge(
                                  maturity: runtime.badgeMaturity,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          PopupMenuButton<_RuntimeAction>(
            enabled: enabled,
            tooltip: runtime.sessionDisplayName,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 180),
            color: palette.elevatedFill,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: palette.stroke),
            ),
            icon: Opacity(
              opacity: enabled ? 1 : 0.45,
              child: AppSymbol(
                'ellipsis',
                size: 18,
                color: palette.secondaryText,
              ),
            ),
            onSelected: (action) {
              switch (action) {
                case _RuntimeAction.configure:
                  onConfigure();
                case _RuntimeAction.rename:
                  onRename();
                case _RuntimeAction.delete:
                  onDelete();
              }
            },
            itemBuilder: (_) => <PopupMenuEntry<_RuntimeAction>>[
              _runtimeMenuItem(
                value: _RuntimeAction.configure,
                symbol: 'slider.horizontal.3',
                title: '配置',
                enabled: enabled,
              ),
              _runtimeMenuItem(
                value: _RuntimeAction.rename,
                symbol: 'pencil',
                title: '重命名',
                enabled: enabled,
              ),
              const PopupMenuDivider(height: 8),
              _runtimeMenuItem(
                value: _RuntimeAction.delete,
                symbol: 'trash',
                title: '删除配置',
                enabled: enabled,
                destructive: true,
              ),
            ],
          ),
          Transform.scale(
            scale: 0.82,
            alignment: Alignment.centerRight,
            child: CupertinoSwitch(
              value: runtime.active,
              activeTrackColor: palette.positive,
              onChanged: enabled ? onActiveChanged : null,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  PopupMenuItem<_RuntimeAction> _runtimeMenuItem({
    required _RuntimeAction value,
    required String symbol,
    required String title,
    required bool enabled,
    bool destructive = false,
  }) {
    return PopupMenuItem<_RuntimeAction>(
      value: value,
      enabled: enabled,
      height: 44,
      child: Row(
        children: <Widget>[
          AppSymbol(
            symbol,
            size: 17,
            color: destructive ? const Color(0xFFFF3B30) : null,
          ),
          const SizedBox(width: 12),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              color: destructive ? const Color(0xFFFF3B30) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _RediscoveryButton extends StatelessWidget {
  const _RediscoveryButton({
    required this.connected,
    required this.loading,
    required this.disabled,
    required this.onPressed,
  });

  final bool connected;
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
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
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
                      child: const AppSymbol('arrow.clockwise', size: 18),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
