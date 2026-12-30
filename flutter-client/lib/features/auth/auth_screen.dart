import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';

class AuthScreen extends StatelessWidget {
  const AuthScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            AuthWelcomeLayout(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const AuthBrandLockup(),
                  const SizedBox(height: 28),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        AppGlassButton(
                          title: '扫码登录',
                          symbol: 'qrcode.viewfinder',
                          style: AppGlassButtonStyle.prominent,
                          onPressed: () => _openQRCodeLogin(context),
                        ),
                        const SizedBox(height: 12),
                        AppGlassButton(
                          title: '手动登录',
                          symbol: 'link',
                          onPressed: () => _openManualLogin(context),
                        ),
                        const SizedBox(height: 4),
                        TextButton(
                          onPressed: () => _openSelfHosted(context),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                            foregroundColor: context.palette.secondaryText,
                            textStyle: const TextStyle(fontSize: 13),
                          ),
                          child: const Text('连接你的自部署实例'),
                        ),
                      ],
                    ),
                  ),
                  if (controller.error != null) ...<Widget>[
                    const SizedBox(height: 16),
                    SizedBox(
                      width: 340,
                      child: Text(
                        controller.error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.palette.danger,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  alignment: Alignment.bottomCenter,
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: SizedBox(
                    height: 52,
                    child: TextButton(
                      onPressed: () => _openPrivacy(context),
                      style: TextButton.styleFrom(
                        foregroundColor: context.palette.secondaryText,
                        textStyle: const TextStyle(fontSize: 13),
                      ),
                      child: const Text('隐私政策'),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openQRCodeLogin(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QRCodeLoginFlow(controller: controller),
      ),
    );
  }

  Future<void> _openManualLogin(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ManualLoginScreen(controller: controller, selfHosted: false),
      ),
    );
  }

  Future<void> _openSelfHosted(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ManualLoginScreen(controller: controller, selfHosted: true),
      ),
    );
  }

  Future<void> _openPrivacy(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyScreen()),
    );
  }
}

class AuthWelcomeLayout extends StatelessWidget {
  const AuthWelcomeLayout({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 48).clamp(0, double.infinity),
            ),
            child: IntrinsicHeight(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[const Spacer(), child, const Spacer()],
              ),
            ),
          ),
        );
      },
    );
  }
}

class AuthBrandLockup extends StatelessWidget {
  const AuthBrandLockup({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const AAWordmark(fontSize: 42),
        const SizedBox(height: 18),
        Text(
          '将这台设备连接到你的工作空间。',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: context.palette.secondaryText,
            fontSize: 17,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

class _AuthNavigationScaffold extends StatelessWidget {
  const _AuthNavigationScaffold({
    required this.title,
    required this.child,
    this.subtitle,
    this.onClose,
    this.showsClose = true,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final VoidCallback? onClose;
  final bool showsClose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 44,
              child: Stack(
                children: <Widget>[
                  if (showsClose)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SheetCloseButton(
                        onPressed:
                            onClose ?? () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  Align(
                    alignment: Alignment.center,
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 34),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 20,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    child,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ManualLoginScreen extends StatefulWidget {
  const ManualLoginScreen({
    super.key,
    required this.controller,
    required this.selfHosted,
  });

  final AppController controller;
  final bool selfHosted;

  @override
  State<ManualLoginScreen> createState() => _ManualLoginScreenState();
}

class _ManualLoginScreenState extends State<ManualLoginScreen> {
  final TextEditingController _server = TextEditingController();
  bool _signingIn = false;
  String? _status;

  @override
  void dispose() {
    _server.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        return _AuthNavigationScaffold(
          title: widget.selfHosted ? '输入服务器' : '手动登录',
          subtitle: widget.selfHosted ? '输入服务器地址，然后使用该服务器的网页登录。' : null,
          onClose: () => Navigator.of(context).maybePop(),
          child: widget.selfHosted
              ? _selfHostedContent(context)
              : _cloudContent(context),
        );
      },
    );
  }

  Widget _cloudContent(BuildContext context) {
    final busy = _signingIn || widget.controller.authenticating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: AppGlassButton(
            title: '连接 Agents Anywhere Cloud',
            symbol: 'cloud',
            style: AppGlassButtonStyle.prominent,
            isLoading: busy,
            disabled: busy,
            onPressed: busy
                ? null
                : () => _startOAuth(AppConfig.defaultServerUrl),
          ),
        ),
        if (busy) ...<Widget>[
          const SizedBox(height: 14),
          Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('取消登录'),
            ),
          ),
        ],
        if (_status != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            _status!,
            style: TextStyle(
              color: context.palette.secondaryText,
              fontSize: 13,
            ),
          ),
        ],
      ],
    );
  }

  Widget _selfHostedContent(BuildContext context) {
    final busy = _signingIn || widget.controller.authenticating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          controller: _server,
          enabled: !busy,
          keyboardType: TextInputType.url,
          autocorrect: false,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _connect(),
          style: const TextStyle(fontSize: 20),
          decoration: const InputDecoration(
            hintText: 'https://your-server.example.com',
            filled: false,
            contentPadding: EdgeInsets.symmetric(vertical: 12),
            border: UnderlineInputBorder(),
            enabledBorder: UnderlineInputBorder(),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(width: 1),
            ),
          ),
        ),
        const SizedBox(height: 16),
        AppGlassButton(
          title: '在浏览器中继续',
          style: AppGlassButtonStyle.prominent,
          isLoading: busy,
          disabled: busy || _server.text.trim().isEmpty,
          onPressed: _server.text.trim().isEmpty ? null : _connect,
        ),
        if (_status != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            _status!,
            style: TextStyle(
              color: context.palette.secondaryText,
              fontSize: 13,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          '将在安全的网页会话中登录服务器。可以使用密码或服务器已配置的 OAuth 登录方式。',
          style: TextStyle(
            color: context.palette.secondaryText,
            fontSize: 14,
            height: 1.45,
          ),
        ),
      ],
    );
  }

  Future<void> _connect() async {
    final value = _server.text.trim();
    if (value.isEmpty || _signingIn) return;
    setState(() {
      _signingIn = true;
      _status = null;
    });
    final normalized = await widget.controller.checkServer(value);
    if (!mounted) return;
    if (normalized == null) {
      setState(() {
        _signingIn = false;
        _status = widget.controller.error;
      });
      return;
    }
    await _startOAuth(normalized);
  }

  Future<void> _startOAuth(String server) async {
    if (_signingIn) return;
    setState(() {
      _signingIn = true;
      _status = null;
    });
    final ok = await widget.controller.loginWithOAuth(server);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      _signingIn = false;
      _status = widget.controller.error;
    });
  }
}

class QRCodeLoginFlow extends StatefulWidget {
  const QRCodeLoginFlow({super.key, required this.controller});

  final AppController controller;

  @override
  State<QRCodeLoginFlow> createState() => _QRCodeLoginFlowState();
}

enum _QRStep { scan, confirm, waiting, success }

class _QRCodeLoginFlowState extends State<QRCodeLoginFlow> {
  _QRStep _step = _QRStep.scan;
  MobileLoginPayload? _payload;
  bool _busy = false;
  String? _error;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return switch (_step) {
      _QRStep.scan => _buildScan(),
      _QRStep.confirm => _buildConfirm(),
      _QRStep.waiting => _buildWaiting(),
      _QRStep.success => _buildSuccess(),
    };
  }

  Widget _buildScan() {
    return _AuthNavigationScaffold(
      title: '扫码登录',
      subtitle: '扫描网页控制台中的登录二维码。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: SizedBox(
              height: 380,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  MobileScanner(
                    onDetect: (capture) {
                      final raw = capture.barcodes
                          .map((item) => item.rawValue)
                          .whereType<String>()
                          .firstOrNull;
                      if (raw != null) _parseQR(raw);
                    },
                    errorBuilder: (_, _) {
                      return ColoredBox(
                        color: Colors.black,
                        child: Center(
                          child: Text(
                            '无法打开相机',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      );
                    },
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 18),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.48),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                      ),
                      child: const Text(
                        '将镜头对准网页上的二维码',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 14),
            Text(
              _error!,
              style: TextStyle(
                color: context.palette.danger,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConfirm() {
    final payload = _payload!;
    return _AuthNavigationScaffold(
      title: '确认登录',
      subtitle: '确定要以 ${payload.userId} 登录吗？',
      onClose: _close,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: context.palette.groupedFill,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: context.palette.stroke),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '服务器',
                  style: TextStyle(
                    color: context.palette.secondaryText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  payload.webUrl,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          AppGlassButton(
            title: '登录',
            style: AppGlassButtonStyle.prominent,
            isLoading: _busy,
            disabled: _busy,
            onPressed: _busy ? null : _requestConfirmation,
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 14),
            Text(
              _error!,
              style: TextStyle(color: context.palette.danger, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWaiting() {
    return _AuthNavigationScaffold(
      title: '在网页上确认',
      subtitle: '请在网页控制台点击确认，然后回到这里。',
      showsClose: !_busy,
      onClose: _close,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: <Widget>[
            const AppSymbol('desktopcomputer.and.arrow.down', size: 58),
            const SizedBox(height: 24),
            Text(
              _error ?? '等待确认',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.palette.secondaryText,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 24),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuccess() {
    return PopScope(
      canPop: false,
      child: AuthWelcomeLayout(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const AppSymbol(
              'checkmark.circle.fill',
              size: 56,
              color: Color(0xFF34C759),
            ),
            const SizedBox(height: 16),
            const Text(
              '登录成功',
              style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              '你的 iPhone 已登录，可以进入工作台继续操作。',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.palette.secondaryText,
                fontSize: 17,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 26),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: AppGlassButton(
                title: '进入工作台',
                symbol: 'arrow.right',
                style: AppGlassButtonStyle.prominent,
                onPressed: () {
                  widget.controller.completePendingSignIn();
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _parseQR(String raw) {
    if (_step != _QRStep.scan || _busy) return;
    try {
      final json = asJsonMap(jsonDecode(raw));
      if (stringValue(json['type']) != 'agents-anywhere.mobile-login' ||
          intValue(json['version']) != 1) {
        setState(() => _error = '这不是 Agents Anywhere 手机登录二维码。');
        return;
      }
      final payload = MobileLoginPayload.fromJson(json);
      if (!payload.isValid) {
        setState(() => _error = '登录二维码内容不完整。');
        return;
      }
      HapticFeedback.selectionClick();
      setState(() {
        _payload = payload;
        _error = null;
        _step = _QRStep.confirm;
      });
    } catch (_) {
      setState(() => _error = '这不是有效的 Agents Anywhere 登录二维码。');
    }
  }

  Future<void> _requestConfirmation() async {
    final payload = _payload;
    if (payload == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.controller.requestMobileLogin(payload);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _step = ok ? _QRStep.waiting : _QRStep.confirm;
      _error = ok ? null : widget.controller.error;
    });
    if (ok) _startPolling();
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 1500), (_) async {
      final payload = _payload;
      if (payload == null || _busy) return;
      final response = await widget.controller.mobileLoginStatus(payload);
      if (!mounted) return;
      if (response == null) {
        _poll?.cancel();
        setState(() => _error = widget.controller.error ?? '无法检查登录状态。');
        return;
      }
      final status = stringValue(response['status']) ?? '';
      switch (status) {
        case 'approved':
          _poll?.cancel();
          setState(() {
            _busy = true;
            _error = null;
          });
          final ok = await widget.controller.exchangeMobileLogin(
            payload,
            enterSignedIn: false,
          );
          if (!mounted) return;
          setState(() {
            _busy = false;
            _step = ok ? _QRStep.success : _QRStep.waiting;
            _error = ok ? null : widget.controller.error;
          });
        case 'rejected':
          _poll?.cancel();
          setState(() => _error = '这次登录请求已被拒绝。');
        case 'expired':
          _poll?.cancel();
          setState(() => _error = '登录请求已过期，请重新扫码。');
        case 'consumed':
          _poll?.cancel();
          setState(() => _error = '这个登录请求已经使用过。');
        default:
          break;
      }
    });
  }

  void _close() {
    _poll?.cancel();
    Navigator.of(context).maybePop();
  }
}

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _AuthNavigationScaffold(
      title: '隐私政策',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _privacySection(
            context,
            'Agents Anywhere',
            'Agents Anywhere 用于连接你选择的工作设备与 Agent 会话。应用本身不运营独立的用户数据存储，登录、会话和文件均由你连接或部署的服务器处理。',
          ),
          _privacySection(
            context,
            '服务器',
            '应用会把登录凭据保存在系统安全存储中，并仅向当前登录的服务器发送会话、设备与附件请求。',
          ),
          _privacySection(
            context,
            '智能体与外部内容',
            '会话内容由你配置的智能体及其运行时处理。打开外部链接前，请确认来源可信。',
          ),
          _privacySection(context, '本地存储', '应用在本机保存登录凭据、界面偏好和必要的会话缓存，方便恢复连接。'),
          _privacySection(
            context,
            '设备权限',
            '相机仅用于扫描登录二维码；照片和文件仅在你主动选择后上传到当前会话。',
          ),
          _privacySection(
            context,
            '保留与删除',
            '你可以在设置中退出登录并清除本机凭据。服务器上的历史记录由部署者按其策略管理。',
          ),
          _privacySection(
            context,
            '联系与支持',
            '如需部署、支持或查看项目源码，请访问 Agents Anywhere 项目仓库。',
          ),
          TextButton.icon(
            onPressed: () => launchUrl(
              Uri.parse('https://github.com/anywhere-labs/Agents-Anywhere'),
              mode: LaunchMode.externalApplication,
            ),
            icon: const AppSymbol('arrow.up.right', size: 17),
            label: const Text('打开项目仓库'),
          ),
        ],
      ),
    );
  }

  Widget _privacySection(BuildContext context, String title, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(
              color: context.palette.secondaryText,
              fontSize: 15,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}
