import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.app,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final AppController app;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final profile = app.profile;
        return SafeArea(
          bottom: false,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              10,
              16,
              28 + MediaQuery.paddingOf(context).bottom,
            ),
            children: <Widget>[
              const Text(
                '设置',
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: palette.groupedFill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: palette.strongFill,
                      foregroundColor: palette.strongForeground,
                      child: Text(
                        profile?.initials ?? 'AA',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            profile?.label ?? 'Agents Anywhere',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (profile?.email?.isNotEmpty == true)
                            Text(
                              profile!.email!,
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.background,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: palette.stroke),
                      ),
                      child: Text(
                        profile?.role == 'admin' ? '管理员' : '成员',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const SectionLabel('连接'),
              _SettingsGroup(
                children: <Widget>[
                  _SettingsRow(
                    icon: LucideIcons.server,
                    title: '服务器',
                    value: Uri.parse(app.serverUrl).host,
                    trailing: Icon(
                      LucideIcons.externalLink,
                      size: 15,
                      color: palette.tertiaryText,
                    ),
                    onTap: () => launchUrl(
                      Uri.parse(app.serverUrl),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  _SettingsRow(
                    icon: LucideIcons.wifi,
                    title: '在线设备',
                    value:
                        '${app.dashboard.connectors.where((device) => device.online).length} / ${app.dashboard.connectors.length}',
                  ),
                  _SettingsRow(
                    icon: LucideIcons.bot,
                    title: 'Agent Runtime',
                    value:
                        '${app.dashboard.runtimes.where((runtime) => runtime.usable).length} / ${app.dashboard.runtimes.length} 可用',
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const SectionLabel('外观'),
              _SettingsGroup(
                children: <Widget>[
                  _ThemeSelector(
                    value: themeMode,
                    onChanged: onThemeModeChanged,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const SectionLabel('关于'),
              const _SettingsGroup(
                children: <Widget>[
                  _SettingsRow(
                    icon: LucideIcons.smartphone,
                    title: 'Flutter Mobile',
                    value: '统一客户端',
                  ),
                  _SettingsRow(
                    icon: LucideIcons.shieldCheck,
                    title: '安全存储',
                    value: 'Keychain / Keystore',
                  ),
                  _SettingsRow(
                    icon: LucideIcons.info,
                    title: 'API',
                    value: '/api/v2',
                  ),
                ],
              ),
              const SizedBox(height: 22),
              OutlinedButton.icon(
                onPressed: () => _confirmLogout(context),
                icon: const Icon(LucideIcons.logOut, size: 17),
                label: const Text('退出登录'),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录？'),
        content: const Text('保存在本机的登录凭据会被删除。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed == true) await app.logout();
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          for (var index = 0; index < children.length; index++) ...<Widget>[
            children[index],
            if (index != children.length - 1)
              Divider(height: 0.7, indent: 48, color: palette.stroke),
          ],
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.value,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18, color: palette.secondaryText),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.secondaryText, fontSize: 12),
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 7),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _ThemeSelector extends StatelessWidget {
  const _ThemeSelector({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: <Widget>[
          Icon(
            LucideIcons.sunMoon,
            size: 18,
            color: context.palette.secondaryText,
          ),
          const SizedBox(width: 13),
          const Text(
            '显示模式',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          const Spacer(),
          SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const <ButtonSegment<ThemeMode>>[
              ButtonSegment<ThemeMode>(
                value: ThemeMode.system,
                icon: Icon(LucideIcons.smartphone, size: 15),
                tooltip: '跟随系统',
              ),
              ButtonSegment<ThemeMode>(
                value: ThemeMode.light,
                icon: Icon(LucideIcons.sun, size: 15),
                tooltip: '浅色',
              ),
              ButtonSegment<ThemeMode>(
                value: ThemeMode.dark,
                icon: Icon(LucideIcons.moon, size: 15),
                tooltip: '深色',
              ),
            ],
            selected: <ThemeMode>{value},
            onSelectionChanged: (selection) => onChanged(selection.first),
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ),
    );
  }
}
