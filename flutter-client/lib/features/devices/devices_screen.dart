import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';

class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key, required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final connectors = app.dashboard.connectors;
        final runtimes = app.dashboard.runtimes;
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: app.refreshDashboard,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                '设备',
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '管理已连接的工作设备与 Agent Runtime',
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GlassIconButton(
                          icon: LucideIcons.refreshCw,
                          tooltip: '刷新',
                          onPressed: app.refreshing
                              ? null
                              : app.refreshDashboard,
                        ),
                      ],
                    ),
                  ),
                ),
                if (connectors.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: LucideIcons.monitor,
                      title: '还没有连接设备',
                      description: '在电脑上启动 Connector 后，设备和可用的智能体会出现在这里。',
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    sliver: SliverList.builder(
                      itemCount: connectors.length,
                      itemBuilder: (context, index) {
                        final connector = connectors[index];
                        final deviceRuntimes = runtimes
                            .where(
                              (runtime) => runtime.connectorId == connector.id,
                            )
                            .toList(growable: false);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _DeviceSection(
                            connector: connector,
                            runtimes: deviceRuntimes,
                            sessionCount: app.dashboard.sessions
                                .where(
                                  (session) =>
                                      session.connectorId == connector.id &&
                                      !session.archived,
                                )
                                .length,
                          ),
                        );
                      },
                    ),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 10 + MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DeviceSection extends StatelessWidget {
  const _DeviceSection({
    required this.connector,
    required this.runtimes,
    required this.sessionCount,
  });

  final DashboardConnector connector;
  final List<DashboardRuntime> runtimes;
  final int sessionCount;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: palette.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.stroke),
                  ),
                  child: Icon(
                    connector.kind == 'desktop'
                        ? LucideIcons.monitor
                        : LucideIcons.server,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        connector.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          StatusDot(
                            color: connector.online
                                ? palette.positive
                                : palette.tertiaryText,
                            glow: connector.online,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            connector.online ? '在线' : '离线',
                            style: TextStyle(
                              color: connector.online
                                  ? palette.positive
                                  : palette.secondaryText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (connector.deviceOs?.isNotEmpty ==
                              true) ...<Widget>[
                            Text(
                              ' · ${connector.deviceOs}',
                              style: TextStyle(
                                color: palette.tertiaryText,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      '$sessionCount',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '会话',
                      style: TextStyle(
                        color: palette.tertiaryText,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 0.7, color: palette.stroke),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 12, 15, 15),
            child: runtimes.isEmpty
                ? Text(
                    '尚未配置 Agent Runtime',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            'AGENT RUNTIME',
                            style: TextStyle(
                              color: palette.tertiaryText,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.55,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${runtimes.where((runtime) => runtime.usable).length} 可用',
                            style: TextStyle(
                              color: palette.tertiaryText,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: runtimes
                            .map((runtime) => _RuntimePill(runtime: runtime))
                            .toList(growable: false),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _RuntimePill extends StatelessWidget {
  const _RuntimePill({required this.runtime});

  final DashboardRuntime runtime;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final active = runtime.usable;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: active
              ? palette.positive.withValues(alpha: 0.25)
              : palette.stroke,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            LucideIcons.bot,
            size: 14,
            color: active ? palette.positive : palette.tertiaryText,
          ),
          const SizedBox(width: 6),
          Text(
            runtime.displayName,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 6),
          Text(
            runtime.transportStatus,
            style: TextStyle(
              color: active ? palette.secondaryText : palette.tertiaryText,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}
