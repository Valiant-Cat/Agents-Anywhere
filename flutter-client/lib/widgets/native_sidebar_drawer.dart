import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';
import 'app_symbol.dart';

/// Mirrors the compact drawer in `SidebarDrawer.swift`. The same spring,
/// reveal width, card scale, overlay and shadow are used on every frame.
class NativeSidebarScaffold extends StatelessWidget {
  const NativeSidebarScaffold({
    super.key,
    required this.isOpen,
    required this.onOpenChanged,
    required this.sidebar,
    required this.child,
    required this.isSplit,
  });

  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;
  final Widget sidebar;
  final Widget child;
  final bool isSplit;

  @override
  Widget build(BuildContext context) {
    if (isSplit) {
      return _SplitSidebarScaffold(
        isOpen: isOpen,
        onOpenChanged: onOpenChanged,
        sidebar: sidebar,
        child: child,
      );
    }
    return _DrawerSidebarScaffold(
      isOpen: isOpen,
      onOpenChanged: onOpenChanged,
      sidebar: sidebar,
      child: child,
    );
  }
}

class _SplitSidebarScaffold extends StatelessWidget {
  const _SplitSidebarScaffold({
    required this.isOpen,
    required this.onOpenChanged,
    required this.sidebar,
    required this.child,
  });

  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;
  final Widget sidebar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final padding = MediaQuery.paddingOf(context);
    return Row(
      children: <Widget>[
        AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          width: isOpen ? 300 : 0,
          clipBehavior: Clip.hardEdge,
          decoration: const BoxDecoration(),
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            minWidth: 300,
            maxWidth: 300,
            child: ColoredBox(
              color: palette.background,
              child: Column(
                children: <Widget>[
                  _SidebarHeader(topInset: padding.top),
                  Expanded(
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: sidebar,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (isOpen) VerticalDivider(width: 0.7, color: palette.stroke),
        Expanded(child: child),
      ],
    );
  }
}

class _DrawerSidebarScaffold extends StatefulWidget {
  const _DrawerSidebarScaffold({
    required this.isOpen,
    required this.onOpenChanged,
    required this.sidebar,
    required this.child,
  });

  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;
  final Widget sidebar;
  final Widget child;

  @override
  State<_DrawerSidebarScaffold> createState() => _DrawerSidebarScaffoldState();
}

class _DrawerSidebarScaffoldState extends State<_DrawerSidebarScaffold>
    with SingleTickerProviderStateMixin {
  static const _response = 0.34;
  static const _dampingRatio = 0.9;
  static const _edgeActivationWidth = AppMetrics.sidebarEdgeActivationWidth;

  late final AnimationController _motion;
  double? _dragStartProgress;
  bool _dragAllowed = false;
  int _generation = 0;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _progress = widget.isOpen ? 1 : 0;
    _motion = AnimationController.unbounded(vsync: this, value: _progress)
      ..addListener(_onMotion);
  }

  void _onMotion() {
    if (mounted) {
      setState(() => _progress = _motion.value.clamp(0.0, 1.0));
    }
  }

  @override
  void didUpdateWidget(covariant _DrawerSidebarScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isOpen == widget.isOpen) return;
    _settle(widget.isOpen ? 1 : 0, notifyParent: false, provideFeedback: false);
  }

  void _settle(
    double rawTarget, {
    bool notifyParent = true,
    bool provideFeedback = true,
    double progressVelocity = 0,
  }) {
    final target = rawTarget.clamp(0.0, 1.0);
    final remaining = target - _motion.value;
    final initialVelocity = remaining.abs() > 0.001
        ? (progressVelocity / remaining).clamp(-8.0, 8.0)
        : 0.0;
    final generation = ++_generation;

    if (provideFeedback &&
        _progress != target &&
        !MediaQuery.disableAnimationsOf(context)) {
      HapticFeedback.lightImpact();
    }

    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion) {
      _motion.value = target;
      if (notifyParent) {
        widget.onOpenChanged(target >= 0.5);
      }
      return;
    }

    final stiffness = math.pow(2 * math.pi / _response, 2).toDouble();
    final simulation = SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: stiffness,
        ratio: _dampingRatio,
      ),
      _motion.value,
      target,
      initialVelocity,
    );
    _motion.animateWith(simulation).whenCompleteOrCancel(() {
      if (!mounted || generation != _generation) return;
      if ((_motion.value - target).abs() < 0.002) {
        _motion.value = target;
      }
      if (notifyParent) {
        widget.onOpenChanged(target >= 0.5);
      }
    });
  }

  void _onHorizontalDragStart(DragStartDetails details, double revealWidth) {
    _dragStartProgress = _motion.value;
    if (_motion.value <= 0.001) {
      _dragAllowed = details.localPosition.dx <= _edgeActivationWidth;
    } else if (_motion.value >= 0.999) {
      _dragAllowed = true;
    } else {
      _dragAllowed = true;
    }
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details, double revealWidth) {
    final start = _dragStartProgress;
    if (start == null || !_dragAllowed) return;
    final delta = details.primaryDelta ?? 0;
    if (_motion.value <= 0.001 && delta < 0) return;
    _generation++;
    _motion.stop();
    _motion.value = (start + details.primaryDelta! / revealWidth).clamp(
      0.0,
      1.0,
    );
  }

  void _onHorizontalDragEnd(DragEndDetails details, double revealWidth) {
    final start = _dragStartProgress;
    _dragStartProgress = null;
    if (start == null || !_dragAllowed) return;
    _dragAllowed = false;
    final velocity = details.velocity.pixelsPerSecond.dx;
    final projected = _motion.value + velocity * 0.2 / revealWidth;
    _settle(projected >= 0.5 ? 1 : 0, progressVelocity: velocity / revealWidth);
  }

  void _onHorizontalDragCancel() {
    final start = _dragStartProgress;
    _dragStartProgress = null;
    _dragAllowed = false;
    if (start == null) return;
    _settle(_motion.value >= 0.5 ? 1 : 0, provideFeedback: false);
  }

  @override
  void dispose() {
    _generation++;
    _motion
      ..removeListener(_onMotion)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final padding = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final revealWidth =
            size.width.clamp(1, double.infinity) *
            AppMetrics.sidebarRevealFraction;
        final scale =
            AppMetrics.sidebarClosedScale +
            ((1 - AppMetrics.sidebarClosedScale) * _progress);
        final cardOffset = revealWidth * _progress;
        final cardRadius = 18 * _progress;
        final closeAreaLeft = cardOffset;

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (details) =>
              _onHorizontalDragStart(details, revealWidth),
          onHorizontalDragUpdate: (details) =>
              _onHorizontalDragUpdate(details, revealWidth),
          onHorizontalDragEnd: (details) =>
              _onHorizontalDragEnd(details, revealWidth),
          onHorizontalDragCancel: _onHorizontalDragCancel,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ColoredBox(color: palette.background),
                IgnorePointer(
                  ignoring: _progress < 0.001,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: revealWidth,
                      height: size.height,
                      child: Transform.scale(
                        scale: scale,
                        alignment: Alignment.centerLeft,
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            ColoredBox(
                              color: palette.background,
                              child: Column(
                                children: <Widget>[
                                  _SidebarHeader(topInset: padding.top),
                                  Expanded(
                                    child: MediaQuery.removePadding(
                                      context: context,
                                      removeTop: true,
                                      child: widget.sidebar,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IgnorePointer(
                              child: ColoredBox(
                                color: palette.background.withValues(
                                  alpha: 0.5 * (1 - _progress),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  ignoring: _progress > 0.999,
                  child: Transform.translate(
                    offset: Offset(cardOffset, 0),
                    child: Container(
                      width: size.width,
                      height: size.height,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: palette.background,
                        borderRadius: BorderRadius.circular(cardRadius),
                        border: Border.all(
                          color: palette.foreground.withValues(
                            alpha: 0.2 * _progress,
                          ),
                          width: 1,
                        ),
                        boxShadow: _progress <= 0.001
                            ? null
                            : <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: 0.28 * _progress,
                                  ),
                                  blurRadius: 18,
                                  offset: const Offset(-3, 0),
                                ),
                              ],
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          widget.child,
                          if (_progress > 0.001)
                            IgnorePointer(
                              child: ColoredBox(
                                color: Colors.white.withValues(
                                  alpha:
                                      AppMetrics.sidebarContentOverlayOpacity *
                                      _progress,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_progress > 0.001)
                  Positioned(
                    left: closeAreaLeft,
                    top: 0,
                    right: 0,
                    bottom: 0,
                    child: Semantics(
                      button: true,
                      label: '关闭侧栏',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _settle(0),
                      ),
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

class _SidebarHeader extends StatelessWidget {
  const _SidebarHeader({required this.topInset});

  final double topInset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: topInset),
      child: SizedBox(
        height: 44,
        child: const Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: AAWordmark(fontSize: 24),
          ),
        ),
      ),
    );
  }
}
