import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Mirrors `ios/.../Views/AppTheme.swift`.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.foreground,
    required this.secondaryText,
    required this.tertiaryText,
    required this.groupedFill,
    required this.sidebarSelection,
    required this.stroke,
    required this.strongFill,
    required this.strongForeground,
    required this.positive,
    required this.warning,
    required this.danger,
    required this.info,
    required this.userBubble,
    required this.composerFill,
    required this.elevatedFill,
    required this.controlShadow,
  });

  final Color background;
  final Color foreground;
  final Color secondaryText;
  final Color tertiaryText;
  final Color groupedFill;
  final Color sidebarSelection;
  final Color stroke;
  final Color strongFill;
  final Color strongForeground;
  final Color positive;
  final Color warning;
  final Color danger;
  final Color info;
  final Color userBubble;
  final Color composerFill;
  final Color elevatedFill;
  final Color controlShadow;

  @override
  AppPalette copyWith({
    Color? background,
    Color? foreground,
    Color? secondaryText,
    Color? tertiaryText,
    Color? groupedFill,
    Color? sidebarSelection,
    Color? stroke,
    Color? strongFill,
    Color? strongForeground,
    Color? positive,
    Color? warning,
    Color? danger,
    Color? info,
    Color? userBubble,
    Color? composerFill,
    Color? elevatedFill,
    Color? controlShadow,
  }) {
    return AppPalette(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      secondaryText: secondaryText ?? this.secondaryText,
      tertiaryText: tertiaryText ?? this.tertiaryText,
      groupedFill: groupedFill ?? this.groupedFill,
      sidebarSelection: sidebarSelection ?? this.sidebarSelection,
      stroke: stroke ?? this.stroke,
      strongFill: strongFill ?? this.strongFill,
      strongForeground: strongForeground ?? this.strongForeground,
      positive: positive ?? this.positive,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      info: info ?? this.info,
      userBubble: userBubble ?? this.userBubble,
      composerFill: composerFill ?? this.composerFill,
      elevatedFill: elevatedFill ?? this.elevatedFill,
      controlShadow: controlShadow ?? this.controlShadow,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      tertiaryText: Color.lerp(tertiaryText, other.tertiaryText, t)!,
      groupedFill: Color.lerp(groupedFill, other.groupedFill, t)!,
      sidebarSelection: Color.lerp(
        sidebarSelection,
        other.sidebarSelection,
        t,
      )!,
      stroke: Color.lerp(stroke, other.stroke, t)!,
      strongFill: Color.lerp(strongFill, other.strongFill, t)!,
      strongForeground: Color.lerp(
        strongForeground,
        other.strongForeground,
        t,
      )!,
      positive: Color.lerp(positive, other.positive, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      info: Color.lerp(info, other.info, t)!,
      userBubble: Color.lerp(userBubble, other.userBubble, t)!,
      composerFill: Color.lerp(composerFill, other.composerFill, t)!,
      elevatedFill: Color.lerp(elevatedFill, other.elevatedFill, t)!,
      controlShadow: Color.lerp(controlShadow, other.controlShadow, t)!,
    );
  }
}

abstract final class AppMetrics {
  static const double maximumContentWidth = 780;
  static const double composerHorizontalInset = 16;
  static const double composerDiameter = 48;
  static const double composerTouchTarget = 44;
  static const double composerSendDiameter = 36;
  static const double composerIconSize = 18;
  static const double composerStopIconSize = 13;
  static const double composerCollapsedInset = 2;
  static const double composerCollapsedRadius = 24;
  static const double composerExpandedRadius = 26;
  static const double composerTextInset = 16;
  static const double composerTextToActions = 10;
  static const double composerExpandedBottomInset = 8;
  static const double composerCollapsedTextGap = 4;
  static const double navigationButton = 44;
  static const double minimumTouchTarget = 44;
  static const double sidebarRevealFraction = 0.75;
  static const double sidebarEdgeActivationWidth = 44;
  static const double sidebarClosedScale = 0.95;
  static const double sidebarContentOverlayOpacity = 0.14;
}

abstract final class AppTheme {
  static const lightPalette = AppPalette(
    background: Color(0xFFFFFFFF),
    foreground: Color(0xFF000000),
    secondaryText: Color(0x94000000),
    tertiaryText: Color(0x61000000),
    groupedFill: Color(0x0A000000),
    sidebarSelection: Color(0x1A000000),
    stroke: Color(0x24000000),
    strongFill: Color(0xFF000000),
    strongForeground: Color(0xFFFFFFFF),
    positive: Color(0xFF34C759),
    warning: Color(0xFFFF9500),
    danger: Color(0xFFFF3B30),
    info: Color(0xFF007AFF),
    userBubble: Color(0xFFF0F0F0),
    composerFill: Color(0xD9FFFFFF),
    elevatedFill: Color(0xF2FFFFFF),
    controlShadow: Color(0x14000000),
  );

  static const darkPalette = AppPalette(
    background: Color(0xFF000000),
    foreground: Color(0xFFFFFFFF),
    secondaryText: Color(0xA8FFFFFF),
    tertiaryText: Color(0x66FFFFFF),
    groupedFill: Color(0x0FFFFFFF),
    sidebarSelection: Color(0x33FFFFFF),
    stroke: Color(0x38FFFFFF),
    strongFill: Color(0xFFFFFFFF),
    strongForeground: Color(0xFF000000),
    positive: Color(0xFF30D158),
    warning: Color(0xFFFF9F0A),
    danger: Color(0xFFFF453A),
    info: Color(0xFF0A84FF),
    userBubble: Color(0xFF212121),
    composerFill: Color(0xE0212121),
    elevatedFill: Color(0xF22E2E2E),
    controlShadow: Color(0x00000000),
  );

  static ThemeData light() => _build(Brightness.light, lightPalette);
  static ThemeData dark() => _build(Brightness.dark, darkPalette);

  static ThemeData _build(Brightness brightness, AppPalette palette) {
    final material = ColorScheme(
      brightness: brightness,
      primary: palette.strongFill,
      onPrimary: palette.strongForeground,
      secondary: palette.info,
      onSecondary: palette.background,
      error: palette.danger,
      onError: palette.background,
      surface: palette.background,
      onSurface: palette.foreground,
    );
    final base = ThemeData(
      useMaterial3: false,
      brightness: brightness,
      colorScheme: material,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      visualDensity: VisualDensity.standard,
      platform: TargetPlatform.iOS,
    );
    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[palette],
      textTheme: base.textTheme.apply(
        bodyColor: palette.foreground,
        displayColor: palette.foreground,
      ),
      dividerTheme: DividerThemeData(
        color: palette.stroke,
        thickness: 0.7,
        space: 0.7,
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: palette.background.withValues(alpha: 0.94),
        foregroundColor: palette.foreground,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: palette.foreground,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.groupedFill,
        hintStyle: TextStyle(color: palette.secondaryText, fontSize: 17),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.stroke),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.foreground, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.elevatedFill,
        modalBackgroundColor: palette.elevatedFill,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.elevatedFill,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        },
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: palette.foreground,
        scaffoldBackgroundColor: palette.background,
        barBackgroundColor: palette.background,
        textTheme: CupertinoTextThemeData(primaryColor: palette.foreground),
      ),
    );
  }
}

extension AppThemeContext on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>()!;

  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

/// Native glass surface approximation. SwiftUI uses `.glassEffect`; the
/// Flutter client keeps the same blur, tint, stroke, corner radius and shadow.
class AppGlassSurface extends StatelessWidget {
  const AppGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding = EdgeInsets.zero,
    this.strokeWidth = 0.8,
    this.shadow = false,
    this.fill,
    this.blur = 24,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final double strokeWidth;
  final bool shadow;
  final Color? fill;
  final double blur;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final resolvedFill = fill ?? palette.composerFill;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow
            ? <BoxShadow>[
                BoxShadow(
                  color: palette.controlShadow,
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: clipBehavior,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: resolvedFill,
              borderRadius: borderRadius,
              border: Border.all(
                color: palette.stroke,
                width: strokeWidth,
                strokeAlign: BorderSide.strokeAlignInside,
              ),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}
