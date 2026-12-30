import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../core/model_config.dart';
import '../../core/models.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/app_symbol.dart';

class ModelConfigPage extends StatefulWidget {
  const ModelConfigPage({super.key, required this.app});

  final AppController app;

  @override
  State<ModelConfigPage> createState() => _ModelConfigPageState();
}

class _ModelConfigPageState extends State<ModelConfigPage> {
  ModelConfigOverview? _overview;
  ModelChannelState? _channel;
  bool _loading = true;
  String? _busyKey;
  String? _selectedChannelId;
  _Feedback? _feedback;
  Timer? _feedbackTimer;
  Timer? _linkPollTimer;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh(showLoading: true));
  }

  @override
  void dispose() {
    _generation += 1;
    _feedbackTimer?.cancel();
    _linkPollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool showLoading = false}) async {
    final api = widget.app.api;
    if (api == null) return;
    final generation = ++_generation;
    if (showLoading && mounted) {
      setState(() => _loading = true);
    }
    try {
      final overview = await api.modelConfigOverview();
      ModelChannelState? channel;
      try {
        channel = await api.modelChannel();
      } on AppException {
        channel = overview.channel;
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _overview = overview;
        _channel = channel;
        _loading = false;
      });
    } on AppException catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _loading = false);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  void _showFeedback(String message, {_FeedbackKind kind = _FeedbackKind.ok}) {
    _feedbackTimer?.cancel();
    if (!mounted) return;
    setState(() => _feedback = _Feedback(kind: kind, message: message));
    _feedbackTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _feedback = null);
    });
  }

  Future<void> _setChannel(String channel) async {
    final api = widget.app.api;
    if (api == null || _channel?.channel == channel) return;
    setState(() => _busyKey = '*');
    try {
      final state = await api.setModelChannel(channel);
      if (!mounted) return;
      setState(() {
        _channel = state;
        _busyKey = null;
      });
      _showFeedback('已切换当前渠道。');
      unawaited(_refresh());
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<void> _setRuntimeChannel(
    ChannelRuntime entry,
    String? channel, {
    bool confirmNativeGlobal = false,
  }) async {
    final api = widget.app.api;
    if (api == null) return;
    final runtime = _runtimeFor(entry.connectorId, entry.runtimeId);
    final needsConfirmation =
        runtime?.modelConnectionScope == 'native_global' &&
        channel != null &&
        channel != modelChannelNative;
    if (needsConfirmation && !confirmNativeGlobal) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('修改运行时的全局设置？'),
          content: Text(
            '${runtime?.sessionDisplayName ?? entry.runtimeId} 没有由 Agents Anywhere 管理的独立实例。'
            '使用此渠道会修改它自己的全局配置，也会影响 Agents Anywhere 之外的用途。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('继续'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    setState(() => _busyKey = entry.id);
    try {
      final state = await api.setRuntimeModelChannel(
        entry.target,
        channel,
        confirmNativeGlobal: needsConfirmation,
      );
      if (!mounted) return;
      setState(() {
        _channel = state;
        _busyKey = null;
      });
      unawaited(_refresh());
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<void> _retryChannel([ChannelRuntime? entry]) async {
    final api = widget.app.api;
    if (api == null) return;
    final key = entry?.id ?? '*';
    setState(() => _busyKey = key);
    try {
      final state = await api.retryModelChannel(entry?.target);
      if (!mounted) return;
      setState(() {
        _channel = state;
        _busyKey = null;
      });
      unawaited(_refresh());
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<void> _addProfile() async {
    final api = widget.app.api;
    if (api == null) return;
    final created = await showModalBottomSheet<ModelProfile>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _ModelProfileEditorSheet(api: api),
    );
    if (created != null && mounted) {
      _showFeedback('配置已保存。');
      await _refresh();
    }
  }

  Future<void> _deleteProfile(ModelProfile profile) async {
    final api = widget.app.api;
    if (api == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除模型配置？'),
        content: Text('删除「${profile.name}」后，使用它的运行时需要先切换到其他渠道。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除', style: TextStyle(color: Color(0xFFFF3B30))),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyKey = 'profile:${profile.id}');
    try {
      await api.deleteModelProfile(profile.id);
      if (!mounted) return;
      setState(() {
        _busyKey = null;
        _selectedChannelId = null;
      });
      _showFeedback('配置已删除。');
      await _refresh();
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<void> _rotateKey(ModelProfile profile) async {
    final api = widget.app.api;
    if (api == null) return;
    setState(() => _busyKey = 'profile:${profile.id}');
    try {
      final state = await api.rotateModelKey(profile.id, allowInterrupt: false);
      if (!mounted) return;
      setState(() {
        _channel = state;
        _busyKey = null;
      });
      _showFeedback('密钥已轮换，使用该渠道的运行时将获得新密钥。');
      await _refresh();
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      if (error.serverCode == 'busy') {
        final confirmed = await _confirmInterrupt();
        if (confirmed == true) {
          await _rotateKeyInterrupting(profile);
          return;
        }
      }
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<void> _rotateKeyInterrupting(ModelProfile profile) async {
    final api = widget.app.api;
    if (api == null) return;
    setState(() => _busyKey = 'profile:${profile.id}');
    try {
      final state = await api.rotateModelKey(profile.id, allowInterrupt: true);
      if (!mounted) return;
      setState(() {
        _channel = state;
        _busyKey = null;
      });
      _showFeedback('密钥已轮换。');
      await _refresh();
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<bool?> _confirmInterrupt() {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('允许中断正在运行的任务？'),
        content: const Text('轮换后，使用 Anywhere 渠道的正在运行任务会被中断，以便写入新密钥。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('继续并轮换'),
          ),
        ],
      ),
    );
  }

  Future<void> _linkTokens() async {
    final api = widget.app.api;
    if (api == null) return;
    setState(() => _busyKey = 'tokens:link');
    try {
      final startUrl = await api.beginTokensLink();
      final uri = Uri.tryParse(startUrl);
      if (uri == null || !const {'http', 'https'}.contains(uri.scheme)) {
        throw const AppException('服务器返回了无效的授权地址');
      }
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) throw const AppException('无法打开浏览器完成授权');
      if (!mounted) return;
      setState(() => _busyKey = null);
      final previousLink = _overview?.tokens?.link;
      _linkPollTimer?.cancel();
      var attempts = 0;
      _linkPollTimer = Timer.periodic(const Duration(seconds: 2), (
        timer,
      ) async {
        attempts += 1;
        if (!mounted || attempts > 60) {
          timer.cancel();
          return;
        }
        final client = widget.app.api;
        if (client == null) return;
        try {
          final overview = await client.modelConfigOverview();
          final current = overview.tokens?.link;
          final finished =
              current?.isLinked == true &&
              (!boolValue(previousLink?.isLinked) ||
                  current?.linkedAt != previousLink?.linkedAt);
          if (!mounted) return;
          if (finished) {
            timer.cancel();
            setState(() {
              _overview = overview;
              _channel = overview.channel ?? _channel;
            });
            _showFeedback('Tokens Anywhere 已连接。');
            unawaited(_refresh());
          }
        } catch (_) {
          // The browser may still be finishing; the next poll retries.
        }
      });
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<void> _syncTokens() async {
    final api = widget.app.api;
    if (api == null) return;
    setState(() => _busyKey = 'tokens:sync');
    try {
      await api.syncTokens();
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback('模型已同步。');
      await _refresh();
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<void> _unlinkTokens() async {
    final api = widget.app.api;
    if (api == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出 Tokens Anywhere？'),
        content: const Text('仍在运行或指定使用 Anywhere 渠道的运行时，需要先切换到其他渠道。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '退出账号',
              style: TextStyle(color: Color(0xFFFF3B30)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyKey = 'tokens:unlink');
    try {
      final revoked = await api.unlinkTokens();
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(
        revoked ? '已退出 Tokens Anywhere。' : '已退出，但未能撤销远端授权。',
        kind: revoked ? _FeedbackKind.ok : _FeedbackKind.warning,
      );
      await _refresh();
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  Future<void> _saveTokensModels(ModelPreferences preferences) async {
    final api = widget.app.api;
    if (api == null) return;
    setState(() => _busyKey = 'tokens:models');
    try {
      final applying = await api.saveTokensModels(preferences);
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(applying ? '已保存，正在更新 Anywhere 渠道的运行时。' : '已保存。');
      await _refresh();
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      _showFeedback(_modelErrorText(error), kind: _FeedbackKind.error);
    }
  }

  DashboardRuntime? _runtimeFor(String connectorId, String runtimeId) {
    for (final runtime in widget.app.dashboard.runtimes) {
      if (runtime.connectorId == connectorId &&
          runtime.runtimeId == runtimeId) {
        return runtime;
      }
    }
    return null;
  }

  String _channelLabel(String id) {
    if (id == modelChannelNative) return '设备自带配置';
    if (id == modelChannelTokens) return 'Tokens Anywhere';
    return _overview?.profileById(id)?.name ?? id;
  }

  List<({String id, String label})> get _channelOptions {
    final options = <({String id, String label})>[
      (id: modelChannelNative, label: _channelLabel(modelChannelNative)),
    ];
    final tokens = _overview?.tokens;
    if (tokens?.available == true && tokens?.link?.isLinked == true) {
      options.add((
        id: modelChannelTokens,
        label: _channelLabel(modelChannelTokens),
      ));
    }
    for (final profile in _overview?.profiles ?? const <ModelProfile>[]) {
      if (!profile.isTokens && profile.isActive) {
        options.add((id: profile.id, label: profile.name));
      }
    }
    final current = _channel?.channel;
    if (current != null && !options.any((option) => option.id == current)) {
      options.add((id: current, label: _channelLabel(current)));
    }
    return options;
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedChannelId != null) {
      return _buildChannelDetail(context, _selectedChannelId!);
    }
    final palette = context.palette;
    final overview = _overview;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      children: <Widget>[
        if (_feedback != null) ...<Widget>[
          _FeedbackBanner(
            feedback: _feedback!,
            onClose: () => setState(() => _feedback = null),
          ),
          const SizedBox(height: 12),
        ],
        if (_loading && overview == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator(strokeWidth: 1.8)),
          )
        else if (overview != null) ...<Widget>[
          if (!overview.secretConfigured) ...<Widget>[
            _NoticeCard(
              symbol: 'exclamationmark.triangle',
              text:
                  '服务器尚未配置至少 32 个字符的 `AGENT_SERVER_SECRET`，暂时不能保存密钥或连接 Tokens Anywhere。',
            ),
            const SizedBox(height: 16),
          ],
          if (overview.tokens?.available == true) ...<Widget>[
            _SettingsCard(
              children: <Widget>[
                _ChannelRow(
                  title: 'Tokens Anywhere',
                  current: _channel?.channel == modelChannelTokens,
                  runtimeCount:
                      _channel?.rowsFor(modelChannelTokens).length ?? 0,
                  switching:
                      _channel
                          ?.rowsFor(modelChannelTokens)
                          .any((entry) => _channelIsInProgress(entry.state)) ??
                      false,
                  attention:
                      _channel
                          ?.rowsFor(modelChannelTokens)
                          .any(
                            (entry) =>
                                entry.state == 'failed' ||
                                entry.state == 'restored',
                          ) ??
                      false,
                  onTap: () =>
                      setState(() => _selectedChannelId = modelChannelTokens),
                ),
              ],
            ),
            const SizedBox(height: 18),
          ],
          ..._buildProfileSections(context, overview),
          const SizedBox(height: 12),
          _SettingsCard(
            children: <Widget>[
              Opacity(
                opacity: overview.secretConfigured && widget.app.isSignedIn
                    ? 1
                    : 0.45,
                child: _SettingsActionRow(
                  symbol: 'plus',
                  title: '添加配置',
                  onTap: overview.secretConfigured && widget.app.isSignedIn
                      ? _addProfile
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            '配置保存后，可在对应渠道页面切换当前渠道，或为单个运行时指定渠道。',
            style: TextStyle(color: palette.secondaryText, fontSize: 13),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildProfileSections(
    BuildContext context,
    ModelConfigOverview overview,
  ) {
    final listed = overview.profiles
        .where((profile) => !(profile.isTokens && profile.isActive))
        .toList(growable: false);
    final enabled = listed.where((profile) => profile.isActive).toList();
    final detached = listed.where((profile) => !profile.isActive).toList();
    return <Widget>[
      if (enabled.isNotEmpty) ...<Widget>[
        _SectionLabel(title: '手动配置'),
        _SettingsCard(
          children: <Widget>[
            for (var index = 0; index < enabled.length; index++) ...<Widget>[
              _ChannelRow(
                title: enabled[index].name,
                current: _channel?.channel == enabled[index].id,
                runtimeCount: _channel?.rowsFor(enabled[index].id).length ?? 0,
                switching:
                    _channel
                        ?.rowsFor(enabled[index].id)
                        .any((entry) => _channelIsInProgress(entry.state)) ??
                    false,
                attention:
                    _channel
                        ?.rowsFor(enabled[index].id)
                        .any(
                          (entry) =>
                              entry.state == 'failed' ||
                              entry.state == 'restored',
                        ) ??
                    false,
                onTap: () =>
                    setState(() => _selectedChannelId = enabled[index].id),
              ),
              if (index != enabled.length - 1)
                Divider(height: 0.7, indent: 16, color: context.palette.stroke),
            ],
          ],
        ),
        const SizedBox(height: 18),
      ],
      if (detached.isNotEmpty) ...<Widget>[
        _SectionLabel(title: '已断开'),
        _SettingsCard(
          children: <Widget>[
            for (var index = 0; index < detached.length; index++) ...<Widget>[
              _ChannelRow(
                title: detached[index].name,
                current: false,
                runtimeCount: 0,
                switching: false,
                attention: false,
                muted: true,
                onTap: () =>
                    setState(() => _selectedChannelId = detached[index].id),
              ),
              if (index != detached.length - 1)
                Divider(height: 0.7, indent: 16, color: context.palette.stroke),
            ],
          ],
        ),
        const SizedBox(height: 18),
      ],
    ];
  }

  Widget _buildChannelDetail(BuildContext context, String channelId) {
    final palette = context.palette;
    final profile = _overview?.profileById(channelId);
    final isTokens = channelId == modelChannelTokens;
    final isNative = channelId == modelChannelNative;
    final current = _channel?.channel == channelId;
    final rows = _channel?.rowsFor(channelId) ?? const <ChannelRuntime>[];
    final offlineWaiting = rows.any((entry) => entry.state == 'waiting_online');
    final inProgress = rows.any((entry) => _channelIsInProgress(entry.state));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 30),
      children: <Widget>[
        if (_feedback != null) ...<Widget>[
          _FeedbackBanner(
            feedback: _feedback!,
            onClose: () => setState(() => _feedback = null),
          ),
          const SizedBox(height: 12),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _selectedChannelId = null),
            icon: const AppSymbol('chevron.left', size: 16),
            label: const Text('模型配置'),
          ),
        ),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _channelLabel(channelId),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (current)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: palette.positive.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '当前使用',
                  style: TextStyle(
                    color: palette.positive,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        if (profile != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            _profileSummary(profile),
            style: TextStyle(color: palette.secondaryText, fontSize: 14),
          ),
        ],
        if (!isNative && !isTokens && !current) ...<Widget>[
          const SizedBox(height: 16),
          AppGlassButton(
            title: '设为当前渠道',
            style: AppGlassButtonStyle.prominent,
            isLoading: _busyKey == '*',
            disabled: _busyKey != null,
            onPressed: () => _setChannel(channelId),
          ),
        ],
        if (isTokens) ...<Widget>[
          const SizedBox(height: 18),
          _buildTokensAccount(context),
        ],
        if (profile != null &&
            !profile.isTokens &&
            profile.isActive) ...<Widget>[
          const SizedBox(height: 18),
          _buildProfileOffers(context, profile),
        ],
        const SizedBox(height: 22),
        _SectionLabel(title: '运行时'),
        if (rows.isEmpty)
          _NoticeCard(symbol: 'info.circle', text: '当前没有运行时指向这个渠道。')
        else ...<Widget>[
          for (final entry in rows) ...<Widget>[
            _RuntimeChannelCard(
              entry: entry,
              runtime: _runtimeFor(entry.connectorId, entry.runtimeId),
              deviceName:
                  widget.app.dashboard.connectorById(entry.connectorId)?.name ??
                  entry.connectorId,
              channelOptions: _channelOptions,
              currentChannel: _channel?.channel ?? modelChannelNative,
              busy: _busyKey == entry.id,
              onChannelChanged: (value) => _setRuntimeChannel(entry, value),
              onRetry: () => _retryChannel(entry),
            ),
            const SizedBox(height: 8),
          ],
        ],
        if (offlineWaiting) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            '部分设备当前离线，上线后会自动继续切换。',
            style: TextStyle(color: palette.secondaryText, fontSize: 13),
          ),
        ],
        if (inProgress || rows.any((entry) => entry.canRetry)) ...<Widget>[
          const SizedBox(height: 12),
          AppGlassButton(
            title: '重试切换',
            symbol: 'arrow.clockwise',
            isLoading: _busyKey == '*',
            disabled: _busyKey != null,
            onPressed: _retryChannel,
          ),
        ],
        if (!isNative && !isTokens && profile != null) ...<Widget>[
          const SizedBox(height: 22),
          _SettingsCard(
            children: <Widget>[
              _SettingsActionRow(
                symbol: 'trash',
                title: '删除配置',
                destructive: true,
                enabled:
                    _overview?.usageOf(profile.id) == 0 &&
                    !(_channel?.uses(profile.id) ?? false) &&
                    _busyKey == null,
                onTap: () => _deleteProfile(profile),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildTokensAccount(BuildContext context) {
    final tokens = _overview?.tokens;
    if (tokens == null || !tokens.available) {
      return const _NoticeCard(
        symbol: 'info.circle',
        text: '此服务器尚未配置 Tokens Anywhere 地址。',
      );
    }
    final link = tokens.link;
    if (link == null || !link.isLinked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _NoticeCard(
            symbol: 'person.crop.circle',
            text: link?.status == 'reauth_required'
                ? 'Tokens Anywhere 授权已过期，请重新连接。'
                : '连接 Tokens Anywhere 账号后，可在所有运行时统一使用它提供的模型。',
          ),
          const SizedBox(height: 12),
          AppGlassButton(
            title: link?.status == 'reauth_required' ? '重新连接账号' : '连接账号',
            symbol: 'link',
            style: AppGlassButtonStyle.prominent,
            isLoading: _busyKey == 'tokens:link',
            onPressed: _linkTokens,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingsCard(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: <Widget>[
                  const AppSymbol('person.crop.circle', size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          link.account.label,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (link.account.email?.isNotEmpty == true) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            link.account.email!,
                            style: TextStyle(
                              color: context.palette.secondaryText,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _TokensAccountSummary(api: widget.app.api!),
        const SizedBox(height: 12),
        _SettingsCard(
          children: <Widget>[
            _SettingsActionRow(
              symbol: 'arrow.clockwise',
              title: '同步模型',
              busy: _busyKey == 'tokens:sync',
              onTap: _busyKey == null ? _syncTokens : null,
            ),
            Divider(height: 0.7, indent: 46, color: context.palette.stroke),
            _SettingsActionRow(
              symbol: 'key',
              title: '轮换账号密钥',
              busy:
                  _overview?.activeTokensProfile != null &&
                  _busyKey == 'profile:${_overview!.activeTokensProfile!.id}',
              onTap: _busyKey == null && _overview?.activeTokensProfile != null
                  ? () => _rotateKey(_overview!.activeTokensProfile!)
                  : null,
            ),
            Divider(height: 0.7, indent: 46, color: context.palette.stroke),
            _SettingsActionRow(
              symbol: 'rectangle.portrait.and.arrow.forward',
              title: '退出 Tokens Anywhere',
              destructive: true,
              busy: _busyKey == 'tokens:unlink',
              onTap: _busyKey == null ? _unlinkTokens : null,
            ),
          ],
        ),
        const SizedBox(height: 18),
        _buildTokensModels(context),
      ],
    );
  }

  Widget _buildTokensModels(BuildContext context) {
    final profile = _overview?.activeTokensProfile;
    final models =
        profile?.offers
            .expand((offer) => offer.models)
            .toList(growable: false) ??
        const <ModelSpec>[];
    if (profile == null || models.isEmpty) {
      return _NoticeCard(
        symbol: 'slider.horizontal.3',
        text: profile == null ? '尚未同步到 Tokens Anywhere 模型配置。' : '这个账号暂时没有可用模型。',
      );
    }
    return _TokensModelsEditor(
      profile: profile,
      busy: _busyKey == 'tokens:models',
      onSave: _saveTokensModels,
    );
  }

  Widget _buildProfileOffers(BuildContext context, ModelProfile profile) {
    if (profile.offers.isEmpty) {
      return const _NoticeCard(symbol: 'info.circle', text: '这个配置没有返回协议或模型信息。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SectionLabel(title: '模型与协议'),
        for (final offer in profile.offers) ...<Widget>[
          _SettingsCard(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _protocolLabel(offer.format),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      offer.baseUrl,
                      style: TextStyle(
                        color: context.palette.secondaryText,
                        fontFamily: 'Menlo',
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      offer.models.isEmpty
                          ? '已发现模型'
                          : '${offer.models.length} 个模型',
                      style: TextStyle(
                        color: context.palette.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                    if (offer.models.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final model in offer.models.take(12))
                            _Tag(text: model.name ?? model.id),
                          if (offer.models.length > 12)
                            _Tag(text: '+${offer.models.length - 12}'),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _TokensAccountSummary extends StatefulWidget {
  const _TokensAccountSummary({required this.api});

  final ApiClient api;

  @override
  State<_TokensAccountSummary> createState() => _TokensAccountSummaryState();
}

class _TokensAccountSummaryState extends State<_TokensAccountSummary> {
  TokensAccountInfo? _account;
  TokensUsage? _usage;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final account = await widget.api.tokensAccount();
      final usage = await widget.api.tokensUsage(days: 30);
      if (!mounted) return;
      setState(() {
        _account = account;
        _usage = usage;
        _loading = false;
      });
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _modelErrorText(error);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (_loading && _account == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator(strokeWidth: 1.8)),
      );
    }
    if (_account == null) {
      return _SettingsCard(
        children: <Widget>[
          _SettingsActionRow(
            symbol: 'arrow.clockwise',
            title: _error ?? '读取 Tokens Anywhere 账户失败',
            onTap: _load,
          ),
        ],
      );
    }
    final balance = _account!.balance;
    final totalRequests =
        _usage?.items.fold<int>(0, (sum, item) => sum + item.requests) ?? 0;
    final totalTokens =
        _usage?.items.fold<int>(0, (sum, item) => sum + item.tokens) ?? 0;
    return _SettingsCard(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '账户余额',
                style: TextStyle(color: palette.secondaryText, fontSize: 13),
              ),
              const SizedBox(height: 4),
              Text(
                _formatYuan(balance.balance),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '可用 ${_formatYuan(balance.available)} · 赠送 ${_formatYuan(balance.bonus)}',
                style: TextStyle(color: palette.secondaryText, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: palette.stroke),
              const SizedBox(height: 12),
              Text(
                '最近 30 天',
                style: TextStyle(color: palette.secondaryText, fontSize: 13),
              ),
              const SizedBox(height: 5),
              Text(
                '$totalRequests 次请求 · ${_formatCompactCount(totalTokens)} tokens',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TokensModelsEditor extends StatefulWidget {
  const _TokensModelsEditor({
    required this.profile,
    required this.busy,
    required this.onSave,
  });

  final ModelProfile profile;
  final bool busy;
  final ValueChanged<ModelPreferences> onSave;

  @override
  State<_TokensModelsEditor> createState() => _TokensModelsEditorState();
}

class _TokensModelsEditorState extends State<_TokensModelsEditor> {
  late Set<String> _disabled;
  late Map<String, String> _names;
  bool _dirty = false;

  List<ModelSpec> get _models {
    final seen = <String>{};
    return <ModelSpec>[
      for (final offer in widget.profile.offers)
        for (final model in offer.models)
          if (seen.add(model.id)) model,
    ];
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant _TokensModelsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.id != widget.profile.id ||
        oldWidget.profile.preferences.disabled.join(',') !=
            widget.profile.preferences.disabled.join(',')) {
      _reset();
    }
  }

  void _reset() {
    _disabled = widget.profile.preferences.disabled.toSet();
    _names = Map<String, String>.from(widget.profile.preferences.names);
    _dirty = false;
  }

  Future<void> _rename(ModelSpec model) async {
    final controller = TextEditingController(
      text: _names[model.id] ?? model.name ?? model.id,
    );
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重命名模型'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: model.id),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == (model.name ?? model.id)) {
      _names.remove(model.id);
    } else {
      _names[model.id] = trimmed;
    }
    setState(() => _dirty = true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final models = _models;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Expanded(child: _SectionLabel(title: '模型')),
            if (_dirty)
              TextButton(
                onPressed: widget.busy
                    ? null
                    : () => widget.onSave(
                        ModelPreferences(
                          disabled: _disabled.toList(growable: false),
                          names: Map<String, String>.from(_names),
                        ),
                      ),
                child: const Text('保存'),
              ),
          ],
        ),
        Text(
          '关闭或重命名只影响 Agents Anywhere，并应用到所有使用 Tokens Anywhere 的运行时。',
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          children: <Widget>[
            for (var index = 0; index < models.length; index++) ...<Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: InkWell(
                        onTap: () => _rename(models[index]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                _names[models[index].id] ??
                                    models[index].name ??
                                    models[index].id,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: _disabled.contains(models[index].id)
                                      ? palette.tertiaryText
                                      : palette.foreground,
                                ),
                              ),
                              if ((_names[models[index].id] ??
                                      models[index].name) !=
                                  null) ...<Widget>[
                                const SizedBox(height: 2),
                                Text(
                                  models[index].id,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.secondaryText,
                                    fontFamily: 'Menlo',
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    Transform.scale(
                      scale: 0.78,
                      alignment: Alignment.centerRight,
                      child: CupertinoSwitch(
                        value: !_disabled.contains(models[index].id),
                        activeTrackColor: palette.positive,
                        onChanged: widget.busy
                            ? null
                            : (enabled) {
                                setState(() {
                                  if (enabled) {
                                    _disabled.remove(models[index].id);
                                  } else {
                                    _disabled.add(models[index].id);
                                  }
                                  _dirty = true;
                                });
                              },
                      ),
                    ),
                  ],
                ),
              ),
              if (index != models.length - 1)
                Divider(height: 0.7, indent: 16, color: palette.stroke),
            ],
          ],
        ),
      ],
    );
  }
}

class _RuntimeChannelCard extends StatelessWidget {
  const _RuntimeChannelCard({
    required this.entry,
    required this.runtime,
    required this.deviceName,
    required this.channelOptions,
    required this.currentChannel,
    required this.busy,
    required this.onChannelChanged,
    required this.onRetry,
  });

  final ChannelRuntime entry;
  final DashboardRuntime? runtime;
  final String deviceName;
  final List<({String id, String label})> channelOptions;
  final String currentChannel;
  final bool busy;
  final ValueChanged<String?> onChannelChanged;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final statusColor = switch (entry.state) {
      'applied' => palette.positive,
      'failed' => palette.danger,
      'restored' => palette.warning,
      'pending' ||
      'waiting_online' ||
      'switching' ||
      'restoring' => palette.info,
      _ => palette.tertiaryText,
    };
    return _SettingsCard(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: _channelIsInProgress(entry.state)
                        ? const CircularProgressIndicator(strokeWidth: 1.6)
                        : Center(child: StatusDot(size: 8, color: statusColor)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          runtime?.sessionDisplayName ?? entry.runtimeId,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          deviceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (busy)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 1.7),
                    )
                  else if (entry.canRetry)
                    IconButton(
                      tooltip: '重试切换',
                      onPressed: onRetry,
                      icon: const AppSymbol('arrow.clockwise', size: 18),
                    )
                  else
                    PopupMenuButton<String?>(
                      tooltip: '选择运行时渠道',
                      initialValue: entry.override,
                      onSelected: onChannelChanged,
                      itemBuilder: (context) => <PopupMenuEntry<String?>>[
                        const PopupMenuItem<String?>(
                          value: null,
                          child: Text('跟随当前渠道'),
                        ),
                        for (final option in channelOptions)
                          PopupMenuItem<String?>(
                            value: option.id,
                            child: Text(option.label),
                          ),
                      ],
                      icon: const AppSymbol('ellipsis', size: 19),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                _channelStateLabel(entry),
                style: TextStyle(color: palette.secondaryText, fontSize: 13),
              ),
              if (runtime?.modelConnectionScope == 'native_global')
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '会修改该运行时自身的全局设置',
                    style: TextStyle(color: palette.warning, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModelProfileEditorSheet extends StatefulWidget {
  const _ModelProfileEditorSheet({required this.api});

  final ApiClient api;

  @override
  State<_ModelProfileEditorSheet> createState() =>
      _ModelProfileEditorSheetState();
}

class _ModelProfileEditorSheetState extends State<_ModelProfileEditorSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _baseUrl = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();
  final Map<String, TextEditingController> _manualBaseUrls =
      <String, TextEditingController>{
        for (final format in _modelFormats) format: TextEditingController(),
      };
  final Map<String, TextEditingController> _models =
      <String, TextEditingController>{
        for (final format in _modelFormats) format: TextEditingController(),
      };
  final Set<String> _enabled = <String>{'openai_chat'};
  bool _manual = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    for (final controller in _manualBaseUrls.values) {
      controller.dispose();
    }
    for (final controller in _models.values) {
      controller.dispose();
    }
    super.dispose();
  }

  bool get _valid {
    if (_name.text.trim().isEmpty || _apiKey.text.trim().isEmpty) return false;
    if (!_manual) return _isHttpUrl(_baseUrl.text);
    return _enabled.isNotEmpty &&
        _enabled.every((format) => _isHttpUrl(_manualBaseUrls[format]!.text));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.elevatedFill,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            18 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const Expanded(
                    child: Text(
                      '添加配置',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _valid && !_saving ? _save : null,
                    child: Text(_saving ? '处理中…' : '保存'),
                  ),
                ],
              ),
              Divider(height: 1, color: palette.stroke),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _SheetField(
                        controller: _name,
                        label: '名称',
                        onChanged: (_) => setState(() {}),
                      ),
                      if (!_manual) ...<Widget>[
                        const SizedBox(height: 12),
                        _SheetField(
                          controller: _baseUrl,
                          label: 'https://api.example.com/v1',
                          keyboardType: TextInputType.url,
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                      const SizedBox(height: 12),
                      _SheetField(
                        controller: _apiKey,
                        label: 'API Key',
                        obscure: true,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '保存后不会再显示密钥，只会保留开头和结尾字符用于识别。',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                        ),
                      ),
                      if (_error != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(color: palette.danger, fontSize: 13),
                        ),
                      ],
                      if (_manual) ...<Widget>[
                        const SizedBox(height: 18),
                        Text(
                          '无法自动识别时，可手动选择协议并填写地址和模型。',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                        for (final format in _modelFormats) ...<Widget>[
                          const SizedBox(height: 12),
                          _SettingsCard(
                            children: <Widget>[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 5, 8, 5),
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        _protocolLabel(format),
                                        style: const TextStyle(fontSize: 15),
                                      ),
                                    ),
                                    CupertinoSwitch(
                                      value: _enabled.contains(format),
                                      activeTrackColor: palette.positive,
                                      onChanged: (value) {
                                        setState(() {
                                          if (value) {
                                            _enabled.add(format);
                                          } else {
                                            _enabled.remove(format);
                                          }
                                        });
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              if (_enabled.contains(format)) ...<Widget>[
                                Divider(height: 0.7, color: palette.stroke),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    12,
                                  ),
                                  child: Column(
                                    children: <Widget>[
                                      TextField(
                                        controller: _manualBaseUrls[format],
                                        keyboardType: TextInputType.url,
                                        autocorrect: false,
                                        onChanged: (_) => setState(() {}),
                                        decoration: const InputDecoration(
                                          labelText: '地址',
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      TextField(
                                        controller: _models[format],
                                        autocorrect: false,
                                        maxLines: 3,
                                        minLines: 2,
                                        style: const TextStyle(
                                          fontFamily: 'Menlo',
                                          fontSize: 13,
                                        ),
                                        decoration: const InputDecoration(
                                          labelText: '模型 ID，每行一个（可选）',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_valid || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final name = _name.text.trim();
    final apiKey = _apiKey.text.trim();
    try {
      final profile = await widget.api.createModelProfile(
        name: name,
        apiKey: apiKey,
        baseUrl: _manual ? null : _baseUrl.text.trim(),
        offers: _manual
            ? <ModelOffer>[
                for (final format in _modelFormats)
                  if (_enabled.contains(format))
                    ModelOffer(
                      format: format,
                      baseUrl: _manualBaseUrls[format]!.text.trim(),
                      models: _parseModelIds(
                        _models[format]!.text,
                      ).map((id) => ModelSpec(id: id)).toList(growable: false),
                    ),
              ]
            : null,
      );
      if (!mounted) return;
      Navigator.of(context).pop(profile);
    } on AppException catch (error) {
      if (!mounted) return;
      final fallback =
          !_manual &&
          const <String>{
            'gateway_address_not_allowed',
            'gateway_unreachable',
            'gateway_protocols_unknown',
          }.contains(error.serverCode);
      setState(() {
        _saving = false;
        _error = _modelErrorText(error);
        if (fallback) {
          _manual = true;
          for (final format in _modelFormats) {
            _manualBaseUrls[format]!.text = _protocolBaseUrl(
              _baseUrl.text,
              format,
            );
          }
        }
      });
    }
  }
}

class _Feedback {
  const _Feedback({required this.kind, required this.message});

  final _FeedbackKind kind;
  final String message;
}

enum _FeedbackKind { ok, warning, error }

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({required this.feedback, required this.onClose});

  final _Feedback feedback;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = switch (feedback.kind) {
      _FeedbackKind.ok => palette.positive,
      _FeedbackKind.warning => palette.warning,
      _FeedbackKind.error => palette.danger,
    };
    final symbol = switch (feedback.kind) {
      _FeedbackKind.ok => 'checkmark.circle',
      _FeedbackKind.warning => 'exclamationmark.triangle',
      _FeedbackKind.error => 'exclamationmark.circle',
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppSymbol(symbol, size: 17, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              feedback.message,
              style: const TextStyle(fontSize: 13, height: 1.35),
            ),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: onClose,
            visualDensity: VisualDensity.compact,
            icon: const AppSymbol('xmark', size: 14),
          ),
        ],
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({
    required this.title,
    required this.current,
    required this.runtimeCount,
    required this.switching,
    required this.attention,
    required this.onTap,
    this.muted = false,
  });

  final String title;
  final bool current;
  final int runtimeCount;
  final bool switching;
  final bool attention;
  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    color: muted ? palette.secondaryText : palette.foreground,
                  ),
                ),
              ),
              if (current) ...<Widget>[
                Text(
                  '当前',
                  style: TextStyle(
                    color: palette.positive,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (switching)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 1.6),
                  ),
                )
              else if (attention)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: StatusDot(size: 8, color: palette.warning),
                ),
              if (runtimeCount > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    '$runtimeCount',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 14,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              AppSymbol('chevron.right', size: 14, color: palette.tertiaryText),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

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
                Divider(height: 0.7, indent: 46, color: palette.stroke),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 7),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: context.palette.secondaryText,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _SettingsActionRow extends StatelessWidget {
  const _SettingsActionRow({
    required this.symbol,
    required this.title,
    required this.onTap,
    this.destructive = false,
    this.enabled = true,
    this.busy = false,
  });

  final String symbol;
  final String title;
  final VoidCallback? onTap;
  final bool destructive;
  final bool enabled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = destructive ? palette.danger : palette.foreground;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: InkWell(
        onTap: enabled && !busy ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            child: Row(
              children: <Widget>[
                AppSymbol(symbol, size: 19, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(color: color, fontSize: 16),
                  ),
                ),
                if (busy)
                  const SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(strokeWidth: 1.6),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.symbol, required this.text});

  final String symbol;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppSymbol(symbol, size: 18, color: palette.secondaryText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.palette.sidebarSelection,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }
}

class _SheetField extends StatelessWidget {
  const _SheetField({
    required this.controller,
    required this.label,
    required this.onChanged,
    this.keyboardType,
    this.obscure = false,
  });

  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      autocorrect: false,
      enableSuggestions: false,
      onChanged: onChanged,
      decoration: InputDecoration(labelText: label),
    );
  }
}

const List<String> _modelFormats = <String>[
  'openai_responses',
  'openai_chat',
  'anthropic',
];

bool _channelIsInProgress(String state) {
  return const <String>{
    'pending',
    'waiting_online',
    'switching',
    'restoring',
  }.contains(state);
}

String _channelStateLabel(ChannelRuntime entry) {
  final label = switch (entry.state) {
    'applied' => '已应用',
    'pending' => '等待处理',
    'waiting_online' => '等待设备上线',
    'switching' => '正在切换',
    'restoring' => '正在恢复',
    'restored' => '已恢复，需要重试',
    'failed' => '切换失败',
    'unsupported' => '不支持模型连接',
    _ => entry.state,
  };
  if (entry.state == 'switching' && entry.step != null) {
    final step = switch (entry.step) {
      'preparing' => '准备配置',
      'activating' => '激活',
      'verifying' => '验证',
      _ => entry.step!,
    };
    return '$label · $step';
  }
  if (entry.state == 'failed' || entry.state == 'restored') {
    final reason = _channelReason(entry.reason);
    if (reason != null) return '$label · $reason';
  }
  return label;
}

String? _channelReason(String? reason) {
  return switch (reason) {
    null || '' => null,
    'model_connection_unsupported' => '此运行时不支持模型连接',
    'not_installed' => '运行时未安装',
    'format_unsupported' => '不支持该模型协议',
    'mode_unsupported' => '不支持该连接方式',
    'models_required' => '至少需要一个模型',
    'model_unavailable' => '模型不可用',
    'confirmation_required' => '需要确认修改全局设置',
    'connector_upgrade_required' => '需要升级 Connector',
    'profile_unavailable' => '配置不可用',
    'validate_failed' => '配置校验失败',
    'start_failed' => '启动失败',
    'verify_failed' => '验证失败',
    'probe_failed' => '探测失败',
    'verify_timeout' => '验证超时',
    'device_offline' => '设备离线',
    'rollback_failed' => '回滚失败',
    'superseded' => '已被新的切换取代',
    _ => '未知原因',
  };
}

String _profileSummary(ModelProfile profile) {
  final parts = <String>[
    profile.isTokens ? 'Tokens Anywhere' : '手动配置',
    if (profile.originHost.isNotEmpty) profile.originHost,
    if (profile.modelCount > 0) '${profile.modelCount} 个模型',
    if (profile.keyHint?.isNotEmpty == true) '密钥 ${profile.keyHint}',
  ];
  return parts.join(' · ');
}

String _protocolLabel(String value) {
  return switch (value) {
    'openai_responses' => 'OpenAI Responses',
    'openai_chat' => 'OpenAI Chat Completions',
    'anthropic' => 'Anthropic Messages',
    _ => value,
  };
}

String _modelErrorText(AppException error) {
  final code = error.serverCode;
  final known = switch (code) {
    'secret_unconfigured' =>
      '服务器尚未配置 AGENT_SERVER_SECRET（至少 32 个字符），因此不能保存密钥或连接账号。',
    'secret_required' => '地址已变更，请重新输入 API Key。',
    'profile_changed' => '配置已在其他位置修改，请刷新后重试。',
    'profile_in_use' => '该配置仍是正在使用的渠道，请先切换到其他渠道。',
    'profile_read_only' => '该配置由其来源管理，不能在此修改。',
    'profile_detached' => '该配置已断开，无法继续使用。',
    'busy' => '有任务正在运行，需要允许中断后才能继续。',
    'too_many_models' => '模型数量过多，请减少后重试。',
    'confirmation_required' => '这会修改运行时自身的全局设置，需要确认。',
    'channel_not_found' => '该渠道已不存在。',
    'channel_in_use' => '仍有运行时使用 Tokens Anywhere，请先切换它们。',
    'runtime_switching' => '运行时正在切换渠道，请稍后重试。',
    'tokens_unconfigured' => '此服务器尚未配置 Tokens Anywhere 地址。',
    'tokens_not_linked' => '请先连接 Tokens Anywhere。',
    'reauth_required' => 'Tokens Anywhere 授权已过期，请重新连接。',
    'rotation_pending' => '上一次密钥轮换仍在检查，请稍后重试。',
    'tokens_unavailable' => 'Tokens Anywhere 暂时不可用。',
    'tokens_not_synced' => '请先同步 Tokens Anywhere 模型。',
    'key_rejected' => 'Tokens Anywhere 拒绝了该实例的密钥。',
    'catalog_empty' => '这个密钥目前无法访问任何模型。',
    'link_expired' => '连接已过期，请重新开始。',
    'invalid_state' => '连接不是从当前浏览器开始的，请重新开始。',
    'invalid_issuer' => '授权来源与配置的 Tokens Anywhere 地址不一致。',
    'access_denied' => '授权已取消。',
    'authorization_failed' => 'Tokens Anywhere 未完成授权。',
    'exchange_failed' => 'Tokens Anywhere 未签发令牌，请重试。',
    'model_connection_unsupported' => '此运行时不支持模型连接。',
    'device_offline' => '设备离线。',
    'models_required' => '此运行时至少需要一个模型。',
    'gateway_address_not_allowed' => '服务器不会访问该私有网络地址，无法自动探测。',
    'gateway_unreachable' => '服务器无法访问该地址，请检查地址。',
    'gateway_key_rejected' => '模型服务拒绝了该密钥，请检查后重试。',
    'gateway_protocols_unknown' => '无法识别该地址支持的协议，请检查地址。',
    _ => null,
  };
  return known ?? error.message;
}

bool _isHttpUrl(String raw) {
  final value = raw.trim();
  if (value.isEmpty || value.contains(RegExp(r'\s'))) return false;
  final uri = Uri.tryParse(value);
  return uri != null &&
      const <String>{'http', 'https'}.contains(uri.scheme.toLowerCase()) &&
      uri.host.isNotEmpty;
}

String _protocolBaseUrl(String address, String format) {
  var value = address.trim();
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  if (format == 'anthropic' && value.endsWith('/v1')) {
    value = value.substring(0, value.length - 3);
  }
  return value;
}

List<String> _parseModelIds(String text) {
  final seen = <String>{};
  final result = <String>[];
  for (final raw in text.split(RegExp(r'[,\n\r]'))) {
    final id = raw.trim();
    if (id.isNotEmpty && seen.add(id)) result.add(id);
  }
  return result;
}

String _formatYuan(String? raw) {
  final value = raw?.trim();
  return '¥${value == null || value.isEmpty ? '0.0000' : value}';
}

String _formatCompactCount(int value) {
  if (value >= 1000000000) return '${(value / 1000000000).toStringAsFixed(1)}B';
  if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
  if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
  return '$value';
}
