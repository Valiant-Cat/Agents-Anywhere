import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';

Future<void> showPairDeviceSheet(BuildContext context, AppController app) {
  final palette = context.palette;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.34),
    builder: (sheetContext) {
      return FractionallySizedBox(
        heightFactor: 0.92,
        child: Material(
          color: palette.elevatedFill,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: PairDeviceSheet(app: app),
        ),
      );
    },
  );
}

enum _PairStep { connection, desktop, cliConfirm, name, cliMethod, code, token }

class PairDeviceSheet extends StatefulWidget {
  const PairDeviceSheet({super.key, required this.app});

  final AppController app;

  @override
  State<PairDeviceSheet> createState() => _PairDeviceSheetState();
}

class _PairDeviceSheetState extends State<PairDeviceSheet> {
  final TextEditingController _nameController = TextEditingController(
    text: '新设备',
  );
  final TextEditingController _codeController = TextEditingController();
  _PairStep _step = _PairStep.connection;
  ConnectorCredential? _credential;
  Timer? _poll;
  bool _working = false;
  bool _copied = false;
  String? _error;

  @override
  void dispose() {
    _poll?.cancel();
    _nameController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  String get _title {
    return switch (_step) {
      _PairStep.connection => '添加设备',
      _PairStep.desktop => '桌面应用',
      _PairStep.cliConfirm => '命令行',
      _PairStep.name => '设备名称',
      _PairStep.cliMethod => '选择配对方式',
      _PairStep.code => '使用配对码',
      _PairStep.token => '使用 Token',
    };
  }

  void _go(_PairStep step) {
    _poll?.cancel();
    _poll = null;
    setState(() {
      _step = step;
      _error = null;
      _copied = false;
    });
  }

  Future<void> _createDevice() async {
    if (_working) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _working = true;
      _error = null;
    });
    final credential = await widget.app.createDevicePairing(name);
    if (!mounted) return;
    setState(() {
      _working = false;
      _credential = credential;
      _error = credential == null ? widget.app.error ?? '创建配对失败' : null;
      if (credential != null) _step = _PairStep.cliMethod;
    });
  }

  Future<void> _claim() async {
    final credential = _credential;
    if (_working || credential == null) return;
    final code = _codeController.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (code.length != 6) return;
    setState(() {
      _working = true;
      _error = null;
    });
    final connector = await widget.app.claimDevicePairing(
      code: code,
      name: credential.connector.name,
      connectorId: credential.connector.id,
      connectorToken: credential.connectorToken,
    );
    if (!mounted) return;
    setState(() {
      _working = false;
      _credential = connector == null
          ? credential
          : credential.copyWith(connector: connector);
      _error = connector == null ? widget.app.error ?? '配对失败' : null;
      if (connector != null) _step = _PairStep.token;
    });
    if (connector != null) _startPolling();
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) async {
      final credential = _credential;
      final api = widget.app.api;
      if (!mounted || credential == null || api == null) return;
      try {
        final connector = await api.connector(credential.connector.id);
        if (!mounted) return;
        widget.app.updateConnector(connector);
        setState(() {
          _credential = credential.copyWith(connector: connector);
        });
        if (connector.online) {
          _poll?.cancel();
          _poll = null;
        }
      } catch (_) {
        // The pairing flow keeps the last known state while the server is
        // temporarily unavailable.
      }
    });
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Row(
            children: <Widget>[
              if (_step != _PairStep.connection)
                _IconRowButton(
                  icon: LucideIcons.chevronLeft,
                  label: '返回',
                  onPressed: _working ? null : _back,
                )
              else
                const SizedBox(width: 52),
              Expanded(
                child: Text(
                  _title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _IconRowButton(
                icon: LucideIcons.x,
                label: '关闭',
                onPressed: _working ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Divider(height: 0.7, color: palette.stroke),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 30),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: _buildStep(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _back() {
    final next = switch (_step) {
      _PairStep.desktop => _PairStep.connection,
      _PairStep.cliConfirm => _PairStep.connection,
      _PairStep.name => _PairStep.cliConfirm,
      _PairStep.cliMethod => _PairStep.name,
      _PairStep.code || _PairStep.token => _PairStep.cliMethod,
      _PairStep.connection => _PairStep.connection,
    };
    _go(next);
  }

  Widget _buildStep() {
    return switch (_step) {
      _PairStep.connection => _connectionStep(),
      _PairStep.desktop => _desktopStep(),
      _PairStep.cliConfirm => _cliConfirmStep(),
      _PairStep.name => _nameStep(),
      _PairStep.cliMethod => _cliMethodStep(),
      _PairStep.code => _codeStep(),
      _PairStep.token => _tokenStep(),
    };
  }

  Widget _connectionStep() {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          '选择设备的连接方式',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          '桌面应用适合日常使用；命令行适合远程主机或无界面设备。',
          style: TextStyle(color: palette.secondaryText, fontSize: 14),
        ),
        const SizedBox(height: 24),
        AppGlassButton(
          title: '桌面应用',
          symbol: 'desktopcomputer',
          style: AppGlassButtonStyle.prominent,
          onPressed: () => _go(_PairStep.desktop),
        ),
        const SizedBox(height: 8),
        Text(
          '在电脑上安装桌面应用，并登录同一账号。设备会自动显示在侧栏。',
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
        const SizedBox(height: 22),
        AppGlassButton(
          title: '命令行',
          symbol: 'terminal',
          onPressed: () => _go(_PairStep.cliConfirm),
        ),
        const SizedBox(height: 8),
        Text(
          '适合通过 CLI 连接远程主机或无界面的设备。',
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
        if (_error != null) _errorText(_error!),
      ],
    );
  }

  Widget _desktopStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const AppSymbol('desktopcomputer', size: 24),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                AppConfig.appName,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          '在电脑上安装桌面应用，使用以下服务器地址登录当前账号。连接后，可以在设备管理中添加 Agent。',
          style: TextStyle(fontSize: 15, height: 1.45),
        ),
        const SizedBox(height: 14),
        SelectableText(
          widget.app.serverUrl,
          style: const TextStyle(
            fontFamily: 'Menlo',
            fontSize: 13,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 24),
        AppGlassButton(
          title: '下载桌面应用',
          style: AppGlassButtonStyle.prominent,
          onPressed: () {
            final base = widget.app.serverUrl.replaceAll(RegExp(r'/$'), '');
            launchUrl(
              Uri.parse('$base/download/'),
              mode: LaunchMode.externalApplication,
            );
          },
        ),
      ],
    );
  }

  Widget _cliConfirmStep() {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          '确定要使用命令行吗？',
          style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        const Text('此方式需要会使用终端以及 uv / uvx 命令行工具。'),
        const SizedBox(height: 8),
        Text(
          '如果使用 Windows 或 macOS，桌面程序的连接和日常使用更方便。',
          style: TextStyle(color: palette.secondaryText, fontSize: 14),
        ),
        const SizedBox(height: 24),
        AppGlassButton(
          title: '继续使用命令行',
          style: AppGlassButtonStyle.prominent,
          onPressed: () => _go(_PairStep.name),
        ),
        const SizedBox(height: 10),
        AppGlassButton(
          title: '使用桌面程序',
          onPressed: () => _go(_PairStep.desktop),
        ),
      ],
    );
  }

  Widget _nameStep() {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          controller: _nameController,
          autofocus: true,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _createDevice(),
          decoration: InputDecoration(
            labelText: '设备名称',
            helperText: '用于在侧栏中识别这台设备。',
            filled: true,
            fillColor: palette.groupedFill,
          ),
        ),
        const SizedBox(height: 24),
        AppGlassButton(
          title: '继续',
          symbol: 'arrow.right',
          style: AppGlassButtonStyle.prominent,
          isLoading: _working,
          disabled: _nameController.text.trim().isEmpty || _working,
          onPressed: _createDevice,
        ),
        if (_error != null) _errorText(_error!),
      ],
    );
  }

  Widget _cliMethodStep() {
    final palette = context.palette;
    final name = _credential?.connector.name ?? _nameController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          name,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          '选择如何把 $name 连接到当前账号。',
          style: TextStyle(color: palette.secondaryText, fontSize: 14),
        ),
        const SizedBox(height: 24),
        AppGlassButton(
          title: '使用配对码',
          symbol: 'number',
          style: AppGlassButtonStyle.prominent,
          onPressed: () => _go(_PairStep.code),
        ),
        const SizedBox(height: 8),
        Text(
          '在设备上运行命令，将生成的六位配对码填回这里。',
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
        const SizedBox(height: 20),
        AppGlassButton(
          title: '使用 Token',
          symbol: 'key',
          onPressed: () => _go(_PairStep.token),
        ),
        const SizedBox(height: 8),
        Text(
          '直接复制完整启动命令到设备终端运行。',
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
        if (_error != null) _errorText(_error!),
      ],
    );
  }

  Widget _codeStep() {
    final palette = context.palette;
    final pairCommand =
        'uvx anywhere-cli pair "${widget.app.serverUrl.replaceAll(RegExp(r'/$'), '')}"';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          _credential?.connector.name ?? '连接设备',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Text(
          '先在目标设备运行以下命令，再填写 CLI 显示的配对码。',
          style: TextStyle(color: palette.secondaryText, fontSize: 14),
        ),
        const SizedBox(height: 14),
        _CommandBlock(
          command: pairCommand,
          copied: _copied,
          onCopy: () => _copy(pairCommand),
        ),
        const SizedBox(height: 22),
        TextField(
          controller: _codeController,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 6,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          style: const TextStyle(
            fontFamily: 'Menlo',
            fontSize: 23,
            letterSpacing: 5,
          ),
          decoration: InputDecoration(
            labelText: '六位配对码',
            counterText: '',
            filled: true,
            fillColor: palette.groupedFill,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _claim(),
        ),
        const SizedBox(height: 18),
        AppGlassButton(
          title: '连接设备',
          symbol: 'link',
          style: AppGlassButtonStyle.prominent,
          isLoading: _working,
          disabled: _codeController.text.length != 6 || _working,
          onPressed: _claim,
        ),
        if (_error != null) _errorText(_error!),
      ],
    );
  }

  Widget _tokenStep() {
    final palette = context.palette;
    final credential = _credential;
    final name = credential?.connector.name ?? '设备';
    final online = credential?.connector.online == true;
    final server = widget.app.serverUrl.replaceAll(RegExp(r'/$'), '');
    final command = credential == null
        ? ''
        : 'uvx anywhere-cli start --server-url "$server" '
              '--connector-id "${credential.connector.id}" '
              '--connector-token "${credential.connectorToken}"';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          name,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Text(
          '在目标设备运行以下命令，将设备连接到当前账号。',
          style: TextStyle(color: palette.secondaryText, fontSize: 14),
        ),
        const SizedBox(height: 14),
        _CommandBlock(
          command: command,
          copied: _copied,
          onCopy: () => _copy(command),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.groupedFill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.stroke),
          ),
          child: Row(
            children: <Widget>[
              if (online)
                const Icon(
                  LucideIcons.circleCheck,
                  size: 20,
                  color: Color(0xFF34C759),
                )
              else
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 1.8),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  online ? '设备已连接' : '等待设备连接…',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        AppGlassButton(
          title: online ? '完成' : '关闭等待',
          style: AppGlassButtonStyle.prominent,
          onPressed: () async {
            await widget.app.refreshDashboard();
            if (mounted) Navigator.of(context).pop();
          },
        ),
        if (_error != null) _errorText(_error!),
      ],
    );
  }

  Widget _errorText(String message) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Text(
        message,
        style: TextStyle(color: context.palette.danger, fontSize: 13),
      ),
    );
  }
}

class _CommandBlock extends StatelessWidget {
  const _CommandBlock({
    required this.command,
    required this.copied,
    required this.onCopy,
  });

  final String command;
  final bool copied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.groupedFill,
            borderRadius: BorderRadius.circular(18),
          ),
          child: SelectableText(
            command,
            style: const TextStyle(
              fontFamily: 'Menlo',
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
        ),
        const SizedBox(height: 10),
        AppGlassButton(
          title: copied ? '已复制' : '复制命令',
          symbol: copied ? 'checkmark.circle' : 'doc.on.doc',
          onPressed: onCopy,
        ),
      ],
    );
  }
}

class _IconRowButton extends StatelessWidget {
  const _IconRowButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 52,
      height: 52,
      child: Tooltip(
        message: label,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: Icon(icon, size: 21),
          ),
        ),
      ),
    );
  }
}
