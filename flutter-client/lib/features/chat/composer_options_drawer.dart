import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';

typedef ComposerSelectionUpdate =
    Future<bool> Function({
      String? modelSelectionId,
      String? permissionSelectionId,
    });

abstract final class ComposerOptionsMetrics {
  static double compactHeight(double availableHeight) {
    if (availableHeight <= 0) return 300;
    final desired = math.min(340.0, math.max(260.0, availableHeight * 0.40));
    return math.min(desired, math.max(200.0, availableHeight * 0.62));
  }

  static double expandedHeight(double availableHeight) {
    return math.max(compactHeight(availableHeight), availableHeight - 8);
  }
}

class ComposerOptionsDrawer extends StatefulWidget {
  const ComposerOptionsDrawer({
    super.key,
    required this.availableHeight,
    required this.onClose,
    required this.onPhotos,
    required this.onFiles,
    required this.onReload,
    this.catalogs,
    this.onApplySelection,
    this.canAttach = true,
    this.isLoading = false,
    this.loadingError,
    this.takeover,
    this.canChangeTakeover = false,
    this.takeoverBusy = false,
    this.onTakeoverChanged,
    this.onOpenSettings,
  });

  final double availableHeight;
  final VoidCallback onClose;
  final VoidCallback onPhotos;
  final VoidCallback onFiles;
  final Future<void> Function() onReload;
  final RuntimeSettingsCatalog? catalogs;
  final ComposerSelectionUpdate? onApplySelection;
  final bool canAttach;
  final bool isLoading;
  final String? loadingError;
  final bool? takeover;
  final bool canChangeTakeover;
  final bool takeoverBusy;
  final ValueChanged<bool>? onTakeoverChanged;
  final VoidCallback? onOpenSettings;

  @override
  State<ComposerOptionsDrawer> createState() => _ComposerOptionsDrawerState();
}

enum _DrawerPage { root, models, permissions }

class _ComposerOptionsDrawerState extends State<ComposerOptionsDrawer> {
  _DrawerPage _page = _DrawerPage.root;
  bool _expanded = false;
  double _dragTranslation = 0;
  bool _applying = false;
  String? _expandedModelId;

  double get _compactHeight =>
      ComposerOptionsMetrics.compactHeight(widget.availableHeight);

  double get _expandedHeight =>
      ComposerOptionsMetrics.expandedHeight(widget.availableHeight);

  double get _baseHeight => _expanded ? _expandedHeight : _compactHeight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onReload();
    });
  }

  double _resolvedHeight(double translation) {
    final raw = _baseHeight - translation;
    if (raw > _expandedHeight) {
      return _expandedHeight + (raw - _expandedHeight) * 0.16;
    }
    if (raw < 72) return math.max(48, 72 + (raw - 72) * 0.18);
    return raw;
  }

  double get _currentHeight => _resolvedHeight(_dragTranslation);

  double get _expansion {
    if (_currentHeight <= _compactHeight) return 0;
    return math.min(
      1,
      (_currentHeight - _compactHeight) /
          math.max(1, _expandedHeight - _compactHeight),
    );
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_applying) return;
    setState(() {
      _dragTranslation += details.delta.dy;
    });
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_applying) return;
    final projected =
        _baseHeight -
        _dragTranslation -
        details.velocity.pixelsPerSecond.dy * 0.12;
    final closeThreshold = _compactHeight * 0.58;
    final expandThreshold =
        _compactHeight + (_expandedHeight - _compactHeight) * 0.30;
    if (projected < closeThreshold) {
      widget.onClose();
      return;
    }
    setState(() {
      _expanded = projected > expandThreshold;
      _dragTranslation = 0;
      if (!_expanded) _page = _DrawerPage.root;
    });
  }

  void _open(_DrawerPage page) {
    if (_applying) return;
    setState(() {
      _page = page;
      _expanded = true;
      _dragTranslation = 0;
    });
  }

  void _back() {
    setState(() {
      _page = _DrawerPage.root;
      _expanded = false;
      _dragTranslation = 0;
    });
  }

  Future<void> _apply({
    String? modelSelectionId,
    String? permissionSelectionId,
  }) async {
    final apply = widget.onApplySelection;
    if (_applying || apply == null) return;
    setState(() => _applying = true);
    final accepted = await apply(
      modelSelectionId: modelSelectionId,
      permissionSelectionId: permissionSelectionId,
    );
    if (!mounted) return;
    setState(() => _applying = false);
    if (accepted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final screenPadding = MediaQuery.paddingOf(context);
    final height = _currentHeight;
    final expansion = _expansion;
    final horizontalGap = 12 * (1 - expansion);
    final radius = 28 - 6 * expansion;
    final totalHeight = height + screenPadding.bottom;
    return Stack(
      alignment: Alignment.bottomCenter,
      children: <Widget>[
        if (expansion > 0.01)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _applying ? null : widget.onClose,
              child: ColoredBox(
                color: Colors.black.withValues(
                  alpha: (context.isDark ? 0.34 : 0.18) * expansion,
                ),
              ),
            ),
          ),
        Positioned(
          left: horizontalGap,
          right: horizontalGap,
          bottom: 0,
          height: totalHeight,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppMetrics.maximumContentWidth,
              ),
              child: Opacity(
                opacity: totalHeight > 0.5 ? 1 : 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: _handleDragUpdate,
                  onVerticalDragEnd: _handleDragEnd,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: context.isDark
                          ? const Color(0xEB212121)
                          : const Color(0xEBFFFFFF),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(radius),
                      ),
                      border: Border.all(color: palette.stroke, width: 0.8),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: context.isDark ? 0.42 : 0.16,
                          ),
                          blurRadius: 26,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: EdgeInsets.only(bottom: screenPadding.bottom),
                      child: Column(
                        children: <Widget>[
                          _DrawerHeader(
                            expanded: _expanded,
                            showsBack: _page != _DrawerPage.root,
                            onBack: _back,
                            onClose: widget.onClose,
                          ),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 160),
                              child: _buildPage(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPage(BuildContext context) {
    return switch (_page) {
      _DrawerPage.root => _buildRoot(context),
      _DrawerPage.models => _buildModels(context),
      _DrawerPage.permissions => _buildPermissions(context),
    };
  }

  Widget _buildRoot(BuildContext context) {
    final palette = context.palette;
    final catalogs = widget.catalogs;
    return ListView(
      key: const ValueKey<_DrawerPage>(_DrawerPage.root),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _AttachmentTile(
                symbol: 'photo.on.rectangle',
                title: '照片',
                onTap: widget.canAttach ? widget.onPhotos : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _AttachmentTile(
                symbol: 'doc',
                title: '文件',
                onTap: widget.canAttach ? widget.onFiles : null,
              ),
            ),
          ],
        ),
        if (!widget.canAttach)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '当前运行状态不支持添加附件',
              style: TextStyle(color: palette.secondaryText, fontSize: 13),
            ),
          ),
        const SizedBox(height: 12),
        if (widget.isLoading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: <Widget>[
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 1.7),
                ),
                const SizedBox(width: 10),
                Text(
                  '正在加载对话选项…',
                  style: TextStyle(color: palette.secondaryText, fontSize: 14),
                ),
              ],
            ),
          ),
        if (widget.loadingError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.loadingError!,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                ),
                TextButton(onPressed: widget.onReload, child: const Text('重试')),
              ],
            ),
          ),
        _OptionSurface(
          child: Column(
            children: <Widget>[
              _OptionRow(
                symbol: 'sparkles',
                title: '模型与推理强度',
                value: _modelLabel(catalogs),
                disabled:
                    widget.isLoading ||
                    catalogs == null ||
                    catalogs.models.isEmpty,
                onTap: () => _open(_DrawerPage.models),
              ),
              Divider(height: 0.7, indent: 52, color: palette.stroke),
              _OptionRow(
                symbol: 'checkmark.shield',
                title: '权限',
                value: _permissionLabel(catalogs),
                disabled:
                    widget.isLoading ||
                    catalogs == null ||
                    catalogs.permissions.isEmpty,
                onTap: () => _open(_DrawerPage.permissions),
              ),
            ],
          ),
        ),
        if (widget.takeover != null) ...<Widget>[
          const SizedBox(height: 12),
          _OptionSurface(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const AppSymbol('hand.raised', size: 19),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          '接管会话',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Transform.scale(
                        scale: 0.78,
                        alignment: Alignment.centerRight,
                        child: CupertinoSwitch(
                          value: widget.takeover!,
                          activeTrackColor: palette.positive,
                          onChanged:
                              widget.canChangeTakeover && !widget.takeoverBusy
                              ? widget.onTakeoverChanged
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.takeover!
                        ? '已开启，可从 Agents Anywhere 继续操作。'
                        : '只读模式，开启接管后可以继续发送消息。',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                  if (widget.onOpenSettings != null) ...<Widget>[
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: widget.onOpenSettings,
                      child: const Text('更多会话设置'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildModels(BuildContext context) {
    final palette = context.palette;
    final catalogs = widget.catalogs;
    if (catalogs == null || catalogs.models.isEmpty) {
      return _DrawerEmpty(
        key: const ValueKey<_DrawerPage>(_DrawerPage.models),
        message: widget.isLoading ? '正在读取模型列表…' : '当前运行时没有可切换的模型',
      );
    }
    return ListView(
      key: const ValueKey<_DrawerPage>(_DrawerPage.models),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: <Widget>[
        for (final model in catalogs.models)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _OptionSurface(
              child: model.reasoning.isEmpty
                  ? _SelectionRow(
                      title: model.option.title,
                      detail: _detail(model.option),
                      selected: _modelSelected(model),
                      disabled: !model.option.enabled || _applying,
                      onTap: () => _apply(
                        modelSelectionId:
                            model.option.selectionId ?? model.option.id,
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        _SelectionRow(
                          title: model.option.title,
                          detail: _detail(model.option),
                          selected: _modelSelected(model),
                          trailingChevron: true,
                          disabled: !model.option.enabled || _applying,
                          onTap: () {
                            setState(() {
                              _expandedModelId =
                                  _expandedModelId == model.option.id
                                  ? null
                                  : model.option.id;
                            });
                          },
                        ),
                        if (_expandedModelId == model.option.id) ...<Widget>[
                          Divider(
                            height: 0.7,
                            indent: 14,
                            color: palette.stroke,
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '思考强度',
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          for (final option in model.reasoning)
                            _SelectionRow(
                              title: option.title,
                              detail: _detail(option),
                              selected: option.selected,
                              disabled: !option.enabled || _applying,
                              onTap: () => _apply(
                                modelSelectionId:
                                    option.selectionId ?? option.id,
                              ),
                            ),
                        ],
                      ],
                    ),
            ),
          ),
      ],
    );
  }

  Widget _buildPermissions(BuildContext context) {
    final catalogs = widget.catalogs;
    if (catalogs == null || catalogs.permissions.isEmpty) {
      return _DrawerEmpty(
        key: const ValueKey<_DrawerPage>(_DrawerPage.permissions),
        message: widget.isLoading ? '正在读取权限列表…' : '当前运行时没有可切换的权限',
      );
    }
    return ListView(
      key: const ValueKey<_DrawerPage>(_DrawerPage.permissions),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: <Widget>[
        _OptionSurface(
          child: Column(
            children: <Widget>[
              for (
                var index = 0;
                index < catalogs.permissions.length;
                index++
              ) ...<Widget>[
                _SelectionRow(
                  title: catalogs.permissions[index].title,
                  detail: _detail(catalogs.permissions[index]),
                  selected: catalogs.permissions[index].selected,
                  disabled: !catalogs.permissions[index].enabled || _applying,
                  onTap: () => _apply(
                    permissionSelectionId:
                        catalogs.permissions[index].selectionId ??
                        catalogs.permissions[index].id,
                  ),
                ),
                if (index != catalogs.permissions.length - 1)
                  Divider(
                    height: 0.7,
                    indent: 14,
                    color: context.palette.stroke,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  bool _modelSelected(RuntimeModelOption model) {
    return model.option.selected ||
        model.reasoning.any((option) => option.selected);
  }

  String _detail(RuntimeCatalogOption option) {
    if (option.enabled) return option.detail;
    return option.disabledReason ?? option.detail;
  }

  String _modelLabel(RuntimeSettingsCatalog? catalogs) {
    if (catalogs == null || catalogs.models.isEmpty) return '默认';
    for (final model in catalogs.models) {
      for (final option in model.reasoning) {
        if (option.selected) {
          return '${model.option.title} · ${option.title}';
        }
      }
      if (model.option.selected) return model.option.title;
    }
    return catalogs.models.first.option.title;
  }

  String _permissionLabel(RuntimeSettingsCatalog? catalogs) {
    if (catalogs == null || catalogs.permissions.isEmpty) return '默认';
    for (final option in catalogs.permissions) {
      if (option.selected) return option.title;
    }
    return catalogs.permissions.first.title;
  }
}

class _DrawerHeader extends StatelessWidget {
  const _DrawerHeader({
    required this.expanded,
    required this.showsBack,
    required this.onBack,
    required this.onClose,
  });

  final bool expanded;
  final bool showsBack;
  final VoidCallback onBack;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: expanded || showsBack ? 66 : 55,
      child: Column(
        children: <Widget>[
          const SizedBox(height: 8),
          Container(
            width: 36,
            height: 5,
            decoration: BoxDecoration(
              color: palette.secondaryText.withValues(alpha: 0.34),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          if (expanded || showsBack)
            Expanded(
              child: Row(
                children: <Widget>[
                  if (showsBack)
                    AppToolbarButton(
                      symbol: 'chevron.left',
                      tooltip: '返回',
                      onPressed: onBack,
                    )
                  else
                    const SizedBox(width: 8),
                  const Spacer(),
                  if (expanded)
                    AppToolbarButton(
                      symbol: 'xmark',
                      tooltip: '关闭',
                      onPressed: onClose,
                    ),
                ],
              ),
            )
          else
            const SizedBox(height: 9),
        ],
      ),
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.symbol,
    required this.title,
    required this.onTap,
  });

  final String symbol;
  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        color: _surfaceColor(context),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 82,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                AppSymbol(symbol, size: 24),
                const SizedBox(height: 9),
                Text(
                  title,
                  style: TextStyle(
                    color: palette.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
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

class _OptionSurface extends StatelessWidget {
  const _OptionSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _surfaceColor(context),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

Color _surfaceColor(BuildContext context) {
  return context.isDark ? const Color(0xF22E2E2E) : const Color(0xF2FFFFFF);
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.symbol,
    required this.title,
    required this.value,
    required this.onTap,
    required this.disabled,
  });

  final String symbol;
  final String title;
  final String value;
  final VoidCallback onTap;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Opacity(
      opacity: disabled ? 0.45 : 1,
      child: InkWell(
        onTap: disabled ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              children: <Widget>[
                AppSymbol(symbol, size: 20),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(title, style: const TextStyle(fontSize: 16)),
                      const SizedBox(height: 3),
                      Text(
                        value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppSymbol(
                  'chevron.right',
                  size: 14,
                  color: palette.secondaryText,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectionRow extends StatelessWidget {
  const _SelectionRow({
    required this.title,
    required this.detail,
    required this.selected,
    required this.disabled,
    required this.onTap,
    this.trailingChevron = false,
  });

  final String title;
  final String detail;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;
  final bool trailingChevron;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Opacity(
      opacity: disabled ? 0.45 : 1,
      child: InkWell(
        onTap: disabled ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (detail.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 3),
                        Text(
                          detail,
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (selected)
                  const Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: AppSymbol('checkmark.circle', size: 18),
                  ),
                if (trailingChevron)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: AppSymbol(
                      'chevron.right',
                      size: 14,
                      color: palette.secondaryText,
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

class _DrawerEmpty extends StatelessWidget {
  const _DrawerEmpty({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        message,
        style: TextStyle(color: context.palette.secondaryText, fontSize: 14),
      ),
    );
  }
}
