import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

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
    );
  }
}

abstract final class AppTheme {
  static const lightPalette = AppPalette(
    background: Color(0xFFFFFFFF),
    foreground: Color(0xFF111111),
    secondaryText: Color(0x8F111111),
    tertiaryText: Color(0x66111111),
    groupedFill: Color(0x0A000000),
    sidebarSelection: Color(0x1A000000),
    stroke: Color(0x24000000),
    strongFill: Color(0xFF111111),
    strongForeground: Color(0xFFFFFFFF),
    positive: Color(0xFF16834A),
    warning: Color(0xFFB35C00),
    danger: Color(0xFFC02B2B),
    info: Color(0xFF1B63C7),
  );

  static const darkPalette = AppPalette(
    background: Color(0xFF000000),
    foreground: Color(0xFFFFFFFF),
    secondaryText: Color(0xA8FFFFFF),
    tertiaryText: Color(0x78FFFFFF),
    groupedFill: Color(0x12FFFFFF),
    sidebarSelection: Color(0x33FFFFFF),
    stroke: Color(0x38FFFFFF),
    strongFill: Color(0xFFFFFFFF),
    strongForeground: Color(0xFF000000),
    positive: Color(0xFF55D68B),
    warning: Color(0xFFFFB454),
    danger: Color(0xFFFF7777),
    info: Color(0xFF75A8FF),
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
      useMaterial3: true,
      brightness: brightness,
      colorScheme: material,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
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
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        elevation: 0,
        backgroundColor: palette.background.withValues(alpha: 0.96),
        indicatorColor: palette.sidebarSelection,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? palette.foreground
                : palette.secondaryText,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          return IconThemeData(
            size: 21,
            color: states.contains(WidgetState.selected)
                ? palette.foreground
                : palette.secondaryText,
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.groupedFill,
        hintStyle: TextStyle(color: palette.tertiaryText, fontSize: 16),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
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
          borderSide: BorderSide(color: palette.foreground, width: 1.2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 48),
          backgroundColor: palette.strongFill,
          foregroundColor: palette.strongForeground,
          disabledBackgroundColor: palette.groupedFill,
          disabledForegroundColor: palette.tertiaryText,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 48),
          foregroundColor: palette.foreground,
          side: BorderSide(color: palette.stroke),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.foreground,
          minimumSize: const Size(44, 44),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? palette.strongForeground
              : palette.background;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? palette.strongFill
              : palette.stroke;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.background,
        modalBackgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: palette.tertiaryText,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.strongFill,
        contentTextStyle: TextStyle(color: palette.strongForeground),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: palette.strongFill,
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
