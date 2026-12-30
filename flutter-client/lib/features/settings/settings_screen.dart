import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';
import 'model_config_screen.dart';

Future<void> showSettingsSheet(
  BuildContext context, {
  required AppController app,
  required ThemeMode themeMode,
  required ValueChanged<ThemeMode> onThemeModeChanged,
  required bool projectMode,
  required bool compactSessions,
  required ValueChanged<bool> onProjectModeChanged,
  required ValueChanged<bool> onCompactSessionsChanged,
  required bool revealAnimations,
  required ValueChanged<bool> onRevealAnimationsChanged,
}) {
  return showModalBottomSheet<void>(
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
          child: SettingsScreen(
            app: app,
            themeMode: themeMode,
            onThemeModeChanged: onThemeModeChanged,
            projectMode: projectMode,
            compactSessions: compactSessions,
            onProjectModeChanged: onProjectModeChanged,
            onCompactSessionsChanged: onCompactSessionsChanged,
            revealAnimations: revealAnimations,
            onRevealAnimationsChanged: onRevealAnimationsChanged,
          ),
        ),
      );
    },
  );
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.app,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.projectMode,
    required this.compactSessions,
    required this.onProjectModeChanged,
    required this.onCompactSessionsChanged,
    required this.revealAnimations,
    required this.onRevealAnimationsChanged,
  });

  final AppController app;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final bool projectMode;
  final bool compactSessions;
  final ValueChanged<bool> onProjectModeChanged;
  final ValueChanged<bool> onCompactSessionsChanged;
  final bool revealAnimations;
  final ValueChanged<bool> onRevealAnimationsChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

enum _SettingsPage {
  root,
  nickname,
  email,
  avatar,
  password,
  appearance,
  language,
  server,
  runtimes,
  privacy,
  about,
}

class _AccountIdentityDraft {
  String text = '';
  String initialText = '';
  String code = '';
  bool didInitialize = false;
  bool isWorking = false;

  bool get hasChanges => text != initialText || code.isNotEmpty;

  void initialize(String value) {
    if (didInitialize) return;
    didInitialize = true;
    text = value;
    initialText = value;
  }
}

class _AccountPasswordDraft {
  String password = '';
  String confirmation = '';
  bool isWorking = false;

  bool get hasChanges => password.isNotEmpty || confirmation.isNotEmpty;

  void clear() {
    password = '';
    confirmation = '';
  }
}

class _AccountAvatarDraft {
  Uint8List? bytes;
  int imageWidth = 0;
  int imageHeight = 0;
  double zoom = 1;
  Offset offset = Offset.zero;
  bool isSaving = false;

  bool get hasChanges => bytes != null;

  void clear() {
    bytes = null;
    imageWidth = 0;
    imageHeight = 0;
    zoom = 1;
    offset = Offset.zero;
  }
}

class _AccountSettingsDrafts {
  final nickname = _AccountIdentityDraft();
  final email = _AccountIdentityDraft();
  final password = _AccountPasswordDraft();
  final avatar = _AccountAvatarDraft();

  bool get hasChanges =>
      nickname.hasChanges ||
      email.hasChanges ||
      password.hasChanges ||
      avatar.hasChanges;

  bool get isWorking =>
      nickname.isWorking ||
      email.isWorking ||
      password.isWorking ||
      avatar.isSaving;
}

class _SettingsScreenState extends State<SettingsScreen> {
  _SettingsPage _page = _SettingsPage.root;
  bool _busy = false;
  final _AccountSettingsDrafts _drafts = _AccountSettingsDrafts();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final padding = MediaQuery.paddingOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_page != _SettingsPage.root) {
          setState(() => _page = _SettingsPage.root);
        } else {
          unawaited(_close());
        }
      },
      child: Scaffold(
        backgroundColor: palette.background,
        resizeToAvoidBottomInset: true,
        body: Column(
          children: <Widget>[
            SizedBox(height: padding.top),
            _SettingsTopBar(
              title: _titleFor(_page),
              showsBack: _page != _SettingsPage.root,
              busy: _busy || _drafts.isWorking,
              onBack: () => setState(() => _page = _SettingsPage.root),
              showsClose: _page == _SettingsPage.root,
              onClose: _busy || _drafts.isWorking ? null : _close,
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: KeyedSubtree(
                  key: ValueKey<_SettingsPage>(_page),
                  child: _buildPage(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _titleFor(_SettingsPage page) {
    return switch (page) {
      _SettingsPage.root => null,
      _SettingsPage.nickname => '昵称',
      _SettingsPage.email => '邮箱',
      _SettingsPage.avatar => '头像',
      _SettingsPage.password => '密码',
      _SettingsPage.appearance => '外观',
      _SettingsPage.language => '语言',
      _SettingsPage.server => '服务器',
      _SettingsPage.runtimes => '模型配置',
      _SettingsPage.privacy => '隐私政策',
      _SettingsPage.about => '关于',
    };
  }

  Widget _buildPage(BuildContext context) {
    return switch (_page) {
      _SettingsPage.root => _buildRoot(context),
      _SettingsPage.nickname => _NicknamePage(
        app: widget.app,
        draft: _drafts.nickname,
        onBusyChanged: (value) => setState(() => _busy = value),
        onSaved: () => setState(() => _page = _SettingsPage.root),
      ),
      _SettingsPage.email => _EmailPage(
        app: widget.app,
        draft: _drafts.email,
        onBusyChanged: (value) => setState(() => _busy = value),
        onSaved: () => setState(() => _page = _SettingsPage.root),
      ),
      _SettingsPage.avatar => _AvatarPage(
        app: widget.app,
        draft: _drafts.avatar,
        onSavingChanged: (value) {
          _drafts.avatar.isSaving = value;
          if (mounted) setState(() {});
        },
        onSaved: () => setState(() => _page = _SettingsPage.root),
      ),
      _SettingsPage.password => _PasswordPage(
        app: widget.app,
        draft: _drafts.password,
        onBusyChanged: (value) => setState(() => _busy = value),
        onSaved: () => setState(() => _page = _SettingsPage.root),
      ),
      _SettingsPage.appearance => _AppearancePage(
        value: widget.themeMode,
        onChanged: widget.onThemeModeChanged,
      ),
      _SettingsPage.language => const _LanguagePage(),
      _SettingsPage.server => _ServerPage(app: widget.app),
      _SettingsPage.runtimes => ModelConfigPage(app: widget.app),
      _SettingsPage.privacy => const _PrivacyPage(),
      _SettingsPage.about => const _AboutPage(),
    };
  }

  Widget _buildRoot(BuildContext context) {
    final app = widget.app;
    final palette = context.palette;
    final profile = app.profile;
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        return ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: <Widget>[
            _AccountSummary(profile: profile),
            const SizedBox(height: 14),
            _SettingsSection(
              title: '账号',
              children: <Widget>[
                _SettingsRow(
                  symbol: 'person.text.rectangle',
                  title: '昵称',
                  value: profile?.displayName,
                  onTap: () => setState(() => _page = _SettingsPage.nickname),
                ),
                _SettingsRow(
                  symbol: 'envelope',
                  title: '邮箱',
                  value: profile?.email,
                  onTap: () => setState(() => _page = _SettingsPage.email),
                ),
                _SettingsRow(
                  symbol: 'person.crop.circle',
                  title: '头像',
                  onTap: () => setState(() => _page = _SettingsPage.avatar),
                ),
                _SettingsRow(
                  symbol: 'key',
                  title: '密码',
                  onTap: () => setState(() => _page = _SettingsPage.password),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _SettingsSection(
              title: '应用',
              children: <Widget>[
                _SettingsRow(
                  symbol: 'circle.lefthalf.filled',
                  title: '外观',
                  value: switch (widget.themeMode) {
                    ThemeMode.system => '跟随系统',
                    ThemeMode.light => '浅色',
                    ThemeMode.dark => '深色',
                  },
                  onTap: () => setState(() => _page = _SettingsPage.appearance),
                ),
                _SettingsRow(
                  symbol: 'globe',
                  title: '语言',
                  value: '简体中文',
                  onTap: () => setState(() => _page = _SettingsPage.language),
                ),
                _SwitchSettingsRow(
                  symbol: 'folder',
                  title: '项目模式',
                  value: widget.projectMode,
                  onChanged: widget.onProjectModeChanged,
                ),
                _SwitchSettingsRow(
                  symbol: 'sidebar.left',
                  title: '单行会话',
                  value: widget.compactSessions,
                  enabled: !widget.projectMode,
                  onChanged: widget.onCompactSessionsChanged,
                ),
              ],
            ),
            const SizedBox(height: 18),
            _RevealAnimationSection(
              value: widget.revealAnimations,
              onChanged: widget.onRevealAnimationsChanged,
            ),
            const SizedBox(height: 18),
            _SettingsSection(
              title: '工作区',
              children: <Widget>[
                _SettingsRow(
                  symbol: 'server.rack',
                  title: '服务器',
                  value: Uri.tryParse(app.serverUrl)?.host,
                  onTap: () => setState(() => _page = _SettingsPage.server),
                ),
                _SettingsRow(
                  symbol: 'slider.horizontal.3',
                  title: '模型配置',
                  onTap: () => setState(() => _page = _SettingsPage.runtimes),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _SettingsSection(
              title: null,
              children: <Widget>[
                _SettingsRow(
                  symbol: 'hand.raised',
                  title: '隐私政策',
                  onTap: () => setState(() => _page = _SettingsPage.privacy),
                ),
                _SettingsRow(
                  symbol: 'info.circle',
                  title: '关于',
                  onTap: () => setState(() => _page = _SettingsPage.about),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _SettingsGroup(
              children: <Widget>[
                InkWell(
                  onTap: _confirmSignOut,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    child: Row(
                      children: <Widget>[
                        AppSymbol(
                          'rectangle.portrait.and.arrow.forward',
                          size: 18,
                          color: palette.danger,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '退出登录',
                          style: TextStyle(color: palette.danger, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              'Agents Anywhere · 2.2.10016',
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.tertiaryText, fontSize: 12),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录？'),
        content: const Text('保存在此设备上的登录凭据会被移除，再次连接时需要重新登录。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '退出登录',
              style: TextStyle(color: Color(0xFFFF3B30)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    Navigator.of(context).pop();
    await widget.app.logout();
  }

  Future<void> _close() async {
    if (_busy || _drafts.isWorking) return;
    if (!_drafts.hasChanges) {
      if (mounted) Navigator.of(context).pop();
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
    if (discard == true && mounted) Navigator.of(context).pop();
  }
}

class _SettingsTopBar extends StatelessWidget {
  const _SettingsTopBar({
    required this.title,
    required this.showsBack,
    required this.busy,
    this.showsClose = true,
    required this.onBack,
    required this.onClose,
  });

  final String? title;
  final bool showsBack;
  final bool busy;
  final bool showsClose;
  final VoidCallback onBack;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: NavigationToolbar(
        leading: showsBack
            ? AppToolbarButton(
                symbol: 'chevron.left',
                tooltip: '返回',
                onPressed: busy ? null : onBack,
              )
            : const SizedBox(width: 44),
        middle: title == null
            ? null
            : Text(
                title!,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
        trailing: showsClose
            ? SheetCloseButton(onPressed: onClose, disabled: busy)
            : const SizedBox(width: 44),
        middleSpacing: 8,
      ),
    );
  }
}

class _AccountSummary extends StatelessWidget {
  const _AccountSummary({required this.profile});

  final UserProfile? profile;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 12, 2, 4),
      child: Row(
        children: <Widget>[
          AccountAvatarView(
            displayName: profile?.label ?? 'Agents Anywhere',
            imageUrl: profile?.avatar,
            size: 60,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  profile?.label ?? 'Agents Anywhere',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (profile?.email?.isNotEmpty == true) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    profile!.email!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 14,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  profile?.role == 'admin' ? '管理员' : '成员',
                  style: TextStyle(color: palette.secondaryText, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 7),
            child: Text(
              title!.toUpperCase(),
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.3,
              ),
            ),
          ),
        _SettingsGroup(children: children),
      ],
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ColoredBox(
        color: palette.groupedFill,
        child: Column(
          children: <Widget>[
            for (var index = 0; index < children.length; index++) ...<Widget>[
              children[index],
              if (index != children.length - 1)
                Divider(height: 0.7, indent: 44, color: palette.stroke),
            ],
          ],
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.symbol,
    required this.title,
    this.value,
    this.onTap,
  });

  final String symbol;
  final String title;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          child: Row(
            children: <Widget>[
              AppSymbol(symbol, size: 19, color: palette.foreground),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 16)),
              ),
              if (value?.trim().isNotEmpty == true) ...<Widget>[
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
              if (onTap != null) ...<Widget>[
                const SizedBox(width: 4),
                AppSymbol(
                  'chevron.right',
                  size: 14,
                  color: palette.tertiaryText,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchSettingsRow extends StatelessWidget {
  const _SwitchSettingsRow({
    required this.symbol,
    required this.title,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String symbol;
  final String title;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 6, 10, 6),
          child: Row(
            children: <Widget>[
              AppSymbol(symbol, size: 19),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 16)),
              ),
              Transform.scale(
                scale: 0.78,
                alignment: Alignment.centerRight,
                child: CupertinoSwitch(
                  value: value,
                  activeTrackColor: palette.positive,
                  onChanged: enabled ? onChanged : null,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _RevealAnimationSection extends StatelessWidget {
  const _RevealAnimationSection({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingsGroup(
          children: <Widget>[
            _SwitchSettingsRow(
              symbol: 'sparkles',
              title: '文字浮现动画',
              value: value,
              onChanged: onChanged,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 0),
          child: Text(
            '关闭后新文字只做透明度渐变，不再模糊上浮。',
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class _NicknamePage extends StatefulWidget {
  const _NicknamePage({
    required this.app,
    required this.draft,
    required this.onBusyChanged,
    required this.onSaved,
  });

  final AppController app;
  final _AccountIdentityDraft draft;
  final ValueChanged<bool> onBusyChanged;
  final VoidCallback onSaved;

  @override
  State<_NicknamePage> createState() => _NicknamePageState();
}

class _NicknamePageState extends State<_NicknamePage> {
  late final TextEditingController _controller;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    widget.draft.initialize(widget.app.profile?.displayName ?? '');
    _controller = TextEditingController(text: widget.draft.text);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = _controller.text.trim();
    final changed = widget.draft.text != widget.draft.initialText;
    final valid = trimmed.isNotEmpty && trimmed.length <= 64;
    return _FormPage(
      children: <Widget>[
        TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onChanged: (value) {
            widget.draft.text = value;
            setState(() {});
          },
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(labelText: '昵称'),
        ),
        const SizedBox(height: 16),
        AppGlassButton(
          title: '保存',
          style: AppGlassButtonStyle.prominent,
          isLoading: _saving,
          disabled: !valid || !changed,
          onPressed: _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    final value = _controller.text.trim();
    if (value.isEmpty || _saving) return;
    setState(() => _saving = true);
    widget.draft.isWorking = true;
    widget.onBusyChanged(true);
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await widget.app.updateProfileName(value);
    widget.draft.isWorking = false;
    widget.onBusyChanged(false);
    if (!mounted) return;
    setState(() => _saving = false);
    if (result != null) {
      widget.draft.initialText = value;
      widget.draft.text = value;
      widget.onSaved();
    } else {
      _showError(context, widget.app.error ?? '保存失败');
    }
  }
}

class _EmailPage extends StatefulWidget {
  const _EmailPage({
    required this.app,
    required this.draft,
    required this.onBusyChanged,
    required this.onSaved,
  });

  final AppController app;
  final _AccountIdentityDraft draft;
  final ValueChanged<bool> onBusyChanged;
  final VoidCallback onSaved;

  @override
  State<_EmailPage> createState() => _EmailPageState();
}

class _EmailPageState extends State<_EmailPage> {
  late final TextEditingController _email;
  late final TextEditingController _code;
  AuthConfig? _config;
  bool _loadingConfig = true;
  bool _saving = false;
  bool _sendingCode = false;
  bool _codeSent = false;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.draft.initialize(widget.app.profile?.email ?? '');
    _email = TextEditingController(text: widget.draft.text);
    _code = TextEditingController(text: widget.draft.code);
    unawaited(_loadConfig());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _normalized => _email.text.trim();

  bool get _validEmail =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_normalized);

  bool get _verificationRequired => _config?.emailVerificationRequired == true;

  bool get _changed =>
      widget.draft.text != widget.draft.initialText ||
      widget.app.profile?.emailVerified != true;

  bool get _canSave =>
      _config != null &&
      _validEmail &&
      _changed &&
      (!_verificationRequired || _code.text.trim().length == 6);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final currentEmail = widget.app.profile?.email;
    final unchangedAndPresent =
        _normalized == (currentEmail ?? '') && (currentEmail ?? '').isNotEmpty;
    return _FormPage(
      children: <Widget>[
        _SettingsGroup(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              child: TextField(
                controller: _email,
                enabled: !_saving,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                onChanged: (value) {
                  widget.draft.text = value;
                  widget.draft.code = '';
                  _code.clear();
                  _codeSent = false;
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: '邮箱',
                  border: InputBorder.none,
                ),
              ),
            ),
          ],
        ),
        if (unchangedAndPresent) ...<Widget>[
          const SizedBox(height: 14),
          _InfoCard(
            rows: <(String, String)>[
              (
                '邮箱状态',
                widget.app.profile?.emailVerified == true ? '已验证' : '未验证',
              ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        if (_loadingConfig)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: CircularProgressIndicator(strokeWidth: 1.8),
            ),
          )
        else if (_config == null)
          _SettingsGroup(
            children: <Widget>[
              _SettingsRow(
                symbol: 'arrow.clockwise',
                title: '重新加载邮箱设置',
                onTap: _loadConfig,
              ),
            ],
          )
        else if (_verificationRequired)
          _SettingsGroup(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                child: TextField(
                  controller: _code,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  maxLength: 6,
                  onChanged: (value) {
                    final digits = value.replaceAll(RegExp(r'\D'), '');
                    if (digits != value) {
                      _code.value = TextEditingValue(
                        text: digits,
                        selection: TextSelection.collapsed(
                          offset: digits.length,
                        ),
                      );
                    }
                    widget.draft.code = digits;
                    setState(() {});
                  },
                  decoration: const InputDecoration(
                    labelText: '邮箱验证码',
                    counterText: '',
                    border: InputBorder.none,
                  ),
                ),
              ),
              Divider(height: 0.7, color: palette.stroke),
              _SettingsRow(
                symbol: 'envelope.badge',
                title: _cooldown > 0 ? '$_cooldown 秒后重新发送' : '发送验证码',
                onTap: _validEmail && _cooldown == 0 && !_sendingCode
                    ? _sendCode
                    : null,
              ),
              if (_codeSent)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: Text(
                    '验证码已发送，请检查邮箱。',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '此服务接受邮箱地址，无需验证码。',
              style: TextStyle(color: palette.secondaryText, fontSize: 13),
            ),
          ),
        const SizedBox(height: 18),
        AppGlassButton(
          title: '保存',
          style: AppGlassButtonStyle.prominent,
          isLoading: _saving,
          disabled: !_canSave,
          onPressed: _save,
        ),
      ],
    );
  }

  Future<void> _loadConfig() async {
    if (mounted) {
      setState(() {
        _loadingConfig = true;
      });
    }
    final config = await widget.app.authConfig();
    if (!mounted) return;
    setState(() {
      _config = config;
      _loadingConfig = false;
    });
  }

  Future<void> _sendCode() async {
    if (!_validEmail || _cooldown > 0 || _sendingCode) return;
    setState(() => _sendingCode = true);
    widget.draft.isWorking = true;
    widget.onBusyChanged(true);
    final result = await widget.app.sendEmailCode(_normalized);
    widget.draft.isWorking = false;
    widget.onBusyChanged(false);
    if (!mounted) return;
    setState(() => _sendingCode = false);
    if (result == null) {
      _showError(context, widget.app.error ?? '验证码发送失败');
      return;
    }
    _timer?.cancel();
    setState(() {
      _cooldown = result.retryAfter < 1 ? 1 : result.retryAfter;
      _codeSent = true;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _cooldown <= 1) {
        timer.cancel();
        if (mounted) setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown -= 1);
      }
    });
  }

  Future<void> _save() async {
    if (!_canSave || _saving) return;
    setState(() => _saving = true);
    widget.draft.isWorking = true;
    widget.onBusyChanged(true);
    FocusManager.instance.primaryFocus?.unfocus();
    final profile = await widget.app.bindEmail(
      email: _normalized,
      code: _verificationRequired ? _code.text.trim() : null,
    );
    widget.draft.isWorking = false;
    widget.onBusyChanged(false);
    if (!mounted) return;
    setState(() => _saving = false);
    if (profile != null) {
      widget.draft.initialText = widget.draft.text;
      widget.draft.code = '';
      _code.clear();
      widget.onSaved();
    } else {
      _showError(context, widget.app.error ?? '邮箱更新失败');
    }
  }
}

class _AvatarPage extends StatefulWidget {
  const _AvatarPage({
    required this.app,
    required this.draft,
    required this.onSavingChanged,
    required this.onSaved,
  });

  final AppController app;
  final _AccountAvatarDraft draft;
  final ValueChanged<bool> onSavingChanged;
  final VoidCallback onSaved;

  @override
  State<_AvatarPage> createState() => _AvatarPageState();
}

class _AvatarPageState extends State<_AvatarPage> {
  static const double _previewSize = 112;
  static const int _maximumInputBytes = 8 * 1024 * 1024;

  bool _loading = false;
  bool _saving = false;
  bool _removing = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final draft = widget.draft;
    final hasSelected = draft.bytes != null;
    return _FormPage(
      children: <Widget>[
        const SizedBox(height: 12),
        Center(
          child: hasSelected
              ? GestureDetector(
                  onPanUpdate: (details) {
                    setState(() {
                      draft.offset = _clampOffset(draft.offset + details.delta);
                    });
                  },
                  child: ClipOval(
                    child: SizedBox(
                      width: _previewSize,
                      height: _previewSize,
                      child: ColoredBox(
                        color: palette.background,
                        child: Transform.translate(
                          offset: draft.offset,
                          child: Transform.scale(
                            scale: draft.zoom,
                            child: Image.memory(
                              draft.bytes!,
                              width: _previewSize,
                              height: _previewSize,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) => const Center(
                                child: AppSymbol(
                                  'exclamationmark.triangle',
                                  size: 28,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : AccountAvatarView(
                  displayName: widget.app.profile?.label ?? 'AA',
                  imageUrl: widget.app.profile?.avatar,
                  size: _previewSize,
                ),
        ),
        const SizedBox(height: 22),
        _SettingsGroup(
          children: <Widget>[
            _SettingsRow(
              symbol: 'photo.on.rectangle',
              title: '选择照片',
              onTap: _loading || _saving ? null : _pickImage,
            ),
          ],
        ),
        if (hasSelected) ...<Widget>[
          const SizedBox(height: 14),
          Text(
            '缩放',
            style: TextStyle(color: palette.secondaryText, fontSize: 14),
          ),
          Slider(
            value: draft.zoom,
            min: 1,
            max: 3,
            onChanged: _saving
                ? null
                : (value) {
                    setState(() {
                      draft.zoom = value;
                      draft.offset = _clampOffset(draft.offset);
                    });
                  },
          ),
        ],
        const SizedBox(height: 16),
        AppGlassButton(
          title: '保存',
          style: AppGlassButtonStyle.prominent,
          isLoading: _saving,
          disabled: !hasSelected || _loading,
          onPressed: _upload,
        ),
        if (widget.app.profile?.avatar?.isNotEmpty == true) ...<Widget>[
          const SizedBox(height: 12),
          AppGlassButton(
            title: '移除头像',
            symbol: 'trash',
            isLoading: _removing,
            disabled: _saving,
            onPressed: _removeAvatar,
          ),
        ],
      ],
    );
  }

  Future<void> _pickImage() async {
    setState(() => _loading = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.image,
        withData: true,
      );
      final bytes = result?.files.single.bytes;
      if (!mounted) return;
      if (bytes == null) {
        setState(() => _loading = false);
        return;
      }
      if (bytes.length > _maximumInputBytes) {
        _showError(context, '请选择小于 8 MB 的图片。');
        setState(() => _loading = false);
        return;
      }
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width;
      final height = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (!mounted) return;
      setState(() {
        widget.draft.bytes = bytes;
        widget.draft.imageWidth = width;
        widget.draft.imageHeight = height;
        widget.draft.zoom = 1;
        widget.draft.offset = Offset.zero;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError(context, '所选文件不是受支持的图片，或无法读取。');
    }
  }

  Offset _clampOffset(Offset candidate) {
    final draft = widget.draft;
    if (draft.imageWidth <= 0 || draft.imageHeight <= 0) return Offset.zero;
    final fill = _fillScaleFor(_previewSize);
    final drawWidth = draft.imageWidth * fill * draft.zoom;
    final drawHeight = draft.imageHeight * fill * draft.zoom;
    final maximumX = ((drawWidth - _previewSize) / 2).clamp(0, double.infinity);
    final maximumY = ((drawHeight - _previewSize) / 2).clamp(
      0,
      double.infinity,
    );
    return Offset(
      candidate.dx.clamp(-maximumX, maximumX).toDouble(),
      candidate.dy.clamp(-maximumY, maximumY).toDouble(),
    );
  }

  double _fillScaleFor(double outputSize) {
    final draft = widget.draft;
    if (draft.imageWidth <= 0 || draft.imageHeight <= 0) return 1;
    return <double>[
      outputSize / draft.imageWidth,
      outputSize / draft.imageHeight,
    ].reduce((left, right) => left > right ? left : right);
  }

  Future<void> _upload() async {
    final bytes = widget.draft.bytes;
    if (bytes == null || _saving) return;
    setState(() => _saving = true);
    widget.draft.isSaving = true;
    widget.onSavingChanged(true);
    try {
      final dataUrl = await _renderAvatarDataUrl(bytes);
      if (!mounted) return;
      final profile = await widget.app.updateAccountAvatar(dataUrl);
      widget.draft.isSaving = false;
      widget.onSavingChanged(false);
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (profile != null) {
          widget.draft.clear();
        }
      });
      if (profile != null) {
        widget.onSaved();
      } else {
        _showError(context, widget.app.error ?? '头像保存失败');
      }
    } catch (_) {
      widget.draft.isSaving = false;
      widget.onSavingChanged(false);
      if (!mounted) return;
      setState(() => _saving = false);
      _showError(context, '头像图片无法处理。');
    }
  }

  Future<String> _renderAvatarDataUrl(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      for (final size in const <int>[256, 224, 192, 160, 128]) {
        final output = await _renderAvatar(image, size.toDouble());
        if (output.length + 22 <= 256 * 1024) {
          return 'data:image/png;base64,${base64Encode(output)}';
        }
      }
      throw StateError('avatar exceeds server size limit');
    } finally {
      image.dispose();
      codec.dispose();
    }
  }

  Future<Uint8List> _renderAvatar(ui.Image image, double outputSize) async {
    final draft = widget.draft;
    final drawScale = _fillScaleFor(outputSize) * draft.zoom;
    final drawWidth = image.width * drawScale;
    final drawHeight = image.height * drawScale;
    final scaledOffset = draft.offset * (outputSize / _previewSize);
    final origin = Offset(
      (outputSize - drawWidth) / 2 + scaledOffset.dx,
      (outputSize - drawHeight) / 2 + scaledOffset.dy,
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final palette = context.palette;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, outputSize, outputSize),
      Paint()..color = palette.background,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(origin.dx, origin.dy, drawWidth, drawHeight),
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    final rendered = await picture.toImage(
      outputSize.round(),
      outputSize.round(),
    );
    picture.dispose();
    try {
      final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('avatar encoding failed');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      rendered.dispose();
    }
  }

  Future<void> _removeAvatar() async {
    if (_removing || _saving) return;
    setState(() => _removing = true);
    widget.draft.isSaving = true;
    widget.onSavingChanged(true);
    final profile = await widget.app.clearAccountAvatar();
    widget.draft.isSaving = false;
    widget.onSavingChanged(false);
    if (!mounted) return;
    setState(() {
      _removing = false;
      if (profile != null) widget.draft.clear();
    });
    if (profile == null) {
      _showError(context, widget.app.error ?? '移除头像失败');
    }
  }
}

class _PasswordPage extends StatefulWidget {
  const _PasswordPage({
    required this.app,
    required this.draft,
    required this.onBusyChanged,
    required this.onSaved,
  });

  final AppController app;
  final _AccountPasswordDraft draft;
  final ValueChanged<bool> onBusyChanged;
  final VoidCallback onSaved;

  @override
  State<_PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<_PasswordPage> {
  late final TextEditingController _password;
  late final TextEditingController _confirmation;
  bool _saving = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _password = TextEditingController(text: widget.draft.password);
    _confirmation = TextEditingController(text: widget.draft.confirmation);
  }

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final valid =
        _password.text.length >= 8 && _password.text == _confirmation.text;
    return _FormPage(
      children: <Widget>[
        TextField(
          controller: _password,
          obscureText: _obscure,
          textInputAction: TextInputAction.next,
          onChanged: (value) {
            widget.draft.password = value;
            setState(() {});
          },
          decoration: InputDecoration(
            labelText: '新密码',
            suffixIcon: IconButton(
              tooltip: _obscure ? '显示密码' : '隐藏密码',
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(
                _obscure ? Icons.visibility_off : Icons.visibility,
                size: 19,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _confirmation,
          obscureText: _obscure,
          textInputAction: TextInputAction.done,
          onChanged: (value) {
            widget.draft.confirmation = value;
            setState(() {});
          },
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(labelText: '确认密码'),
        ),
        const SizedBox(height: 10),
        Text(
          '至少 8 位字符。修改密码不会退出当前设备。',
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
        const SizedBox(height: 18),
        AppGlassButton(
          title: '保存',
          style: AppGlassButtonStyle.prominent,
          isLoading: _saving,
          disabled: !valid,
          onPressed: _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    if (_saving ||
        _password.text.length < 8 ||
        _password.text != _confirmation.text) {
      return;
    }
    setState(() => _saving = true);
    widget.draft.isWorking = true;
    widget.onBusyChanged(true);
    FocusManager.instance.primaryFocus?.unfocus();
    final saved = await widget.app.changePassword(
      currentPassword: '',
      newPassword: _password.text,
    );
    widget.draft.isWorking = false;
    widget.onBusyChanged(false);
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) {
      widget.draft.clear();
      widget.onSaved();
    } else {
      _showError(context, widget.app.error ?? '修改密码失败');
    }
  }
}

class _AppearancePage extends StatelessWidget {
  const _AppearancePage({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        _SettingsGroup(
          children: <Widget>[
            _AppearanceRow(
              icon: 'desktopcomputer',
              title: '跟随系统',
              description: '自动匹配设备的浅色或深色外观。',
              selected: value == ThemeMode.system,
              onTap: () => onChanged(ThemeMode.system),
            ),
            _AppearanceRow(
              icon: 'checkmark.circle',
              title: '浅色',
              description: '始终使用浅色外观。',
              selected: value == ThemeMode.light,
              onTap: () => onChanged(ThemeMode.light),
            ),
            _AppearanceRow(
              icon: 'circle.lefthalf.filled',
              title: '深色',
              description: '始终使用深色外观。',
              selected: value == ThemeMode.dark,
              onTap: () => onChanged(ThemeMode.dark),
            ),
          ],
        ),
      ],
    );
  }
}

class _AppearanceRow extends StatelessWidget {
  const _AppearanceRow({
    required this.icon,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String icon;
  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: <Widget>[
            AppSymbol(icon, size: 21),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            if (selected) const AppSymbol('checkmark.circle', size: 19),
          ],
        ),
      ),
    );
  }
}

class _LanguagePage extends StatelessWidget {
  const _LanguagePage();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return _FormPage(
      children: <Widget>[
        const _InfoCard(rows: <(String, String)>[('当前语言', '简体中文')]),
        const SizedBox(height: 14),
        AppGlassButton(
          title: '打开系统设置',
          symbol: 'server.rack',
          onPressed: () => launchUrl(
            Uri.parse('app-settings:'),
            mode: LaunchMode.externalApplication,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '语言会跟随系统设置。',
          style: TextStyle(color: palette.secondaryText, fontSize: 14),
        ),
      ],
    );
  }
}

class _ServerPage extends StatelessWidget {
  const _ServerPage({required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        _SettingsGroup(
          children: <Widget>[
            _SettingsRow(
              symbol: 'wifi',
              title: '连接状态',
              value: app.dashboard.connectors.any((item) => item.online)
                  ? '已连接'
                  : '离线',
            ),
          ],
        ),
        const SizedBox(height: 14),
        _SettingsGroup(
          children: <Widget>[
            InkWell(
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: app.serverUrl));
                if (context.mounted) {
                  ScaffoldMessenger.maybeOf(
                    context,
                  )?.showSnackBar(const SnackBar(content: Text('服务器地址已复制')));
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: SelectableText(
                        app.serverUrl,
                        style: const TextStyle(
                          fontFamily: 'Menlo',
                          fontSize: 13,
                        ),
                      ),
                    ),
                    AppSymbol(
                      'doc.on.doc',
                      size: 17,
                      color: palette.secondaryText,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PrivacyPage extends StatelessWidget {
  const _PrivacyPage();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: <Widget>[
        const Text(
          'Agents Anywhere 隐私政策',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        Text(
          'Agents Anywhere 仅保存连接你的自托管服务器所需的凭据，并把会话草稿、界面偏好和本地附件预览保存在设备上。会话内容由你配置的服务器与工作设备处理。',
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 15,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '退出登录会移除本机保存的访问令牌。工作设备上的会话文件与历史由服务器和你配置的 Connector 管理。',
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 15,
            height: 1.55,
          ),
        ),
      ],
    );
  }
}

class _AboutPage extends StatelessWidget {
  const _AboutPage();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return _FormPage(
      children: <Widget>[
        const _InfoCard(
          rows: <(String, String)>[
            ('版本', '2.2.10016'),
            ('构建', '12'),
            ('客户端', 'Flutter'),
          ],
        ),
        const SizedBox(height: 14),
        _SettingsGroup(
          children: <Widget>[
            const _SettingsRow(
              symbol: 'doc',
              title: '开源许可',
              value: 'Lucide · ISC',
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          'Agents Anywhere',
          textAlign: TextAlign.center,
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
      ],
    );
  }
}

class _FormPage extends StatelessWidget {
  const _FormPage({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: children,
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: <Widget>[
          for (var index = 0; index < rows.length; index++) ...<Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    rows[index].$1,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: SelectableText(
                      rows[index].$2,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
            if (index != rows.length - 1)
              Divider(height: 16, color: palette.stroke),
          ],
        ],
      ),
    );
  }
}

void _showError(BuildContext context, String message) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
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
