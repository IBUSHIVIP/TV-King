import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// TV King 的语义色板（深 / 浅两套），按 Apple HIG 的「按角色命名、随外观切换」原则组织。
///
/// 设计主张（point of view）：**暖琥珀放映厅** —— 深色像熄灯的放映厅，海报是唯一的彩色内容，
/// 琥珀色只留给「主操作 / 当前选中 / 播放进度」；浅色像白纸节目单，界面退到纸面，内容站前面。
@immutable
class KekysPalette extends ThemeExtension<KekysPalette> {
  const KekysPalette({
    required this.isDark,
    required this.bg,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceInput,
    required this.border,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentInk,
    required this.onAccent,
    required this.dangerSurface,
    required this.dangerText,
    required this.dangerBorder,
    required this.progressTrack,
    required this.focusRing,
  });

  final bool isDark;
  final Color bg;
  final Color surface;
  final Color surfaceRaised;
  final Color surfaceInput;
  final Color border;
  final Color divider;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  /// 琥珀色：用于填充（主按钮、选中态、进度）与深色外观下的图标 / 强调文字。
  final Color accent;

  /// 浅色外观下「琥珀色文字 / 图标」的深色替代，保证在浅底上 ≥ 4.5:1。
  final Color accentInk;

  /// 琥珀色填充上的文字色（深色字，对比度 ≥ 4.5:1）。
  final Color onAccent;

  final Color dangerSurface;
  final Color dangerText;
  final Color dangerBorder;
  final Color progressTrack;
  final Color focusRing;

  static const KekysPalette dark = KekysPalette(
    isDark: true,
    bg: Color(0xFF0E1014),
    surface: Color(0xFF161A21),
    surfaceRaised: Color(0xFF1F242F),
    surfaceInput: Color(0xFF1A1F29),
    border: Color(0xFF3A4252),
    divider: Color(0xFF242A35),
    textPrimary: Color(0xFFF5F7FA),
    textSecondary: Color(0xFFC3CAD5),
    textTertiary: Color(0xFF9AA3B2),
    accent: Color(0xFFFFB020),
    accentInk: Color(0xFFFFB020),
    onAccent: Color(0xFF1A1300),
    dangerSurface: Color(0xFF3A1D1D),
    dangerText: Color(0xFFFFB4B4),
    dangerBorder: Color(0xFF8C4444),
    progressTrack: Color(0xFF262C38),
    focusRing: Color(0xFFFFB020),
  );

  static const KekysPalette light = KekysPalette(
    isDark: false,
    bg: Color(0xFFF2F3F5),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFE8EBF0),
    surfaceInput: Color(0xFFE8EBF0),
    border: Color(0xFFC3C9D4),
    divider: Color(0xFFDDE1E8),
    textPrimary: Color(0xFF14171C),
    textSecondary: Color(0xFF434B59),
    textTertiary: Color(0xFF5F6979),
    accent: Color(0xFFC27A00),
    accentInk: Color(0xFF7A4300),
    onAccent: Color(0xFF1F1500),
    dangerSurface: Color(0xFFFCEBEB),
    dangerText: Color(0xFF9B1C1C),
    dangerBorder: Color(0xFFE0A0A0),
    progressTrack: Color(0xFFD5DAE2),
    focusRing: Color(0xFF7A4300),
  );

  @override
  KekysPalette copyWith({
    bool? isDark,
    Color? bg,
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceInput,
    Color? border,
    Color? divider,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? accentInk,
    Color? onAccent,
    Color? dangerSurface,
    Color? dangerText,
    Color? dangerBorder,
    Color? progressTrack,
    Color? focusRing,
  }) {
    return KekysPalette(
      isDark: isDark ?? this.isDark,
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceInput: surfaceInput ?? this.surfaceInput,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      accentInk: accentInk ?? this.accentInk,
      onAccent: onAccent ?? this.onAccent,
      dangerSurface: dangerSurface ?? this.dangerSurface,
      dangerText: dangerText ?? this.dangerText,
      dangerBorder: dangerBorder ?? this.dangerBorder,
      progressTrack: progressTrack ?? this.progressTrack,
      focusRing: focusRing ?? this.focusRing,
    );
  }

  @override
  KekysPalette lerp(ThemeExtension<KekysPalette>? other, double t) {
    if (other is! KekysPalette) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t) ?? b;
    return KekysPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      bg: c(bg, other.bg),
      surface: c(surface, other.surface),
      surfaceRaised: c(surfaceRaised, other.surfaceRaised),
      surfaceInput: c(surfaceInput, other.surfaceInput),
      border: c(border, other.border),
      divider: c(divider, other.divider),
      textPrimary: c(textPrimary, other.textPrimary),
      textSecondary: c(textSecondary, other.textSecondary),
      textTertiary: c(textTertiary, other.textTertiary),
      accent: c(accent, other.accent),
      accentInk: c(accentInk, other.accentInk),
      onAccent: c(onAccent, other.onAccent),
      dangerSurface: c(dangerSurface, other.dangerSurface),
      dangerText: c(dangerText, other.dangerText),
      dangerBorder: c(dangerBorder, other.dangerBorder),
      progressTrack: c(progressTrack, other.progressTrack),
      focusRing: c(focusRing, other.focusRing),
    );
  }
}

/// 版式刻度：紧凑（手机竖屏，宽 < 700）与常规（桌面 / 平板）两套。
@immutable
class KekysLayout extends ThemeExtension<KekysLayout> {
  const KekysLayout({required this.compact});

  final bool compact;

  @override
  KekysLayout copyWith({bool? compact}) =>
      KekysLayout(compact: compact ?? this.compact);

  @override
  KekysLayout lerp(ThemeExtension<KekysLayout>? other, double t) =>
      other is KekysLayout && t >= 0.5 ? other : this;
}

/// WCAG 相对亮度对比度（用于单测锁定色板 ≥ 4.5:1）。
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// 网格布局：按可用宽度切换列数、间距与卡片高宽比（窄屏用更「高」的卡片，避免标题被挤压）。
SliverGridDelegateWithMaxCrossAxisExtent gridDelegateFor(double width) {
  if (width < 600) {
    return const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 132,
      childAspectRatio: 0.50,
      crossAxisSpacing: 12,
      mainAxisSpacing: 16,
    );
  }
  if (width < 960) {
    return const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 156,
      childAspectRatio: 0.52,
      crossAxisSpacing: 14,
      mainAxisSpacing: 18,
    );
  }
  return const SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 176,
    childAspectRatio: 0.56,
    crossAxisSpacing: 16,
    mainAxisSpacing: 18,
  );
}

bool isCompactWidth(BuildContext context) {
  final layout = Theme.of(context).extension<KekysLayout>();
  if (layout != null) return layout.compact;
  return MediaQuery.sizeOf(context).width < 700;
}

/// 紧凑与常规布局的常用间距。
class KekysSpace {
  KekysSpace._();

  static double page(BuildContext context) => isCompactWidth(context) ? 16 : 24;

  static EdgeInsets grid(BuildContext context) => isCompactWidth(context)
      ? const EdgeInsets.fromLTRB(16, 14, 16, 24)
      : const EdgeInsets.fromLTRB(24, 18, 24, 28);

  static double gap(BuildContext context) => isCompactWidth(context) ? 12 : 16;

  static const double radiusCard = 16;
  static const double radiusControl = 12;
  static const double radiusPanel = 20;
  static const double radiusSheet = 24;
}

extension KekysContext on BuildContext {
  KekysPalette get c =>
      Theme.of(this).extension<KekysPalette>() ?? KekysPalette.dark;

  TextTheme get t => Theme.of(this).textTheme;
}

class KekysTheme {
  KekysTheme._();

  static ThemeData dark({bool compact = false}) =>
      build(palette: KekysPalette.dark, compact: compact);

  static ThemeData light({bool compact = false}) =>
      build(palette: KekysPalette.light, compact: compact);

  static ThemeData build({
    required KekysPalette palette,
    required bool compact,
  }) {
    final p = palette;
    final scheme = ColorScheme.fromSeed(
      seedColor: p.accent,
      brightness: p.isDark ? Brightness.dark : Brightness.light,
    ).copyWith(
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.accentInk,
      onSecondary: p.isDark ? p.onAccent : Colors.white,
      surface: p.surface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      outline: p.border,
      outlineVariant: p.divider,
      error: p.dangerText,
      onError: p.isDark ? const Color(0xFF3A0B0B) : Colors.white,
      surfaceContainerHighest: p.surfaceRaised,
    );

    final text = _textTheme(p, compact);
    final controlMinHeight = compact ? 44.0 : 34.0;
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
    );
    final iconSize = compact ? 22.0 : 20.0;

    return ThemeData(
      useMaterial3: true,
      brightness: p.isDark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[p, KekysLayout(compact: compact)],
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.bg,
      cardColor: p.surface,
      dividerColor: p.divider,
      focusColor: p.focusRing.withValues(alpha: 0.22),
      hoverColor: p.textPrimary.withValues(alpha: 0.06),
      highlightColor: p.focusRing.withValues(alpha: 0.10),
      splashColor: p.focusRing.withValues(alpha: 0.12),
      materialTapTargetSize: compact
          ? MaterialTapTargetSize.padded
          : MaterialTapTargetSize.shrinkWrap,
      textTheme: text,
      primaryTextTheme: text,
      iconTheme: IconThemeData(color: p.textSecondary, size: iconSize),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        foregroundColor: p.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: text.titleSmall?.copyWith(
          fontSize: compact ? 17 : 16,
          fontWeight: FontWeight.w700,
        ),
      ),
      dividerTheme: DividerThemeData(color: p.divider, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
          disabledBackgroundColor: p.surfaceRaised,
          disabledForegroundColor: p.textTertiary,
          minimumSize: Size(0, controlMinHeight),
          padding: EdgeInsets.symmetric(horizontal: compact ? 18 : 14),
          textStyle: text.labelLarge,
          shape: buttonShape,
          overlayColor: p.onAccent.withValues(alpha: 0.12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          backgroundColor: p.surface,
          disabledForegroundColor: p.textTertiary,
          minimumSize: Size(0, controlMinHeight),
          padding: EdgeInsets.symmetric(horizontal: compact ? 18 : 14),
          side: BorderSide(color: p.border),
          textStyle: text.labelLarge,
          shape: buttonShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.textSecondary,
          disabledForegroundColor: p.textTertiary,
          minimumSize: Size(
            compact ? 44 : 28,
            compact ? 44 : 32,
          ),
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 8),
          textStyle: text.labelLarge,
          shape: buttonShape,
          overlayColor: p.focusRing.withValues(alpha: 0.10),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: p.textSecondary,
          disabledForegroundColor: p.textTertiary,
          minimumSize: Size(
            compact ? 44 : 32,
            compact ? 44 : 32,
          ),
          padding: EdgeInsets.all(compact ? 10 : 6),
          iconSize: iconSize,
          shape: buttonShape,
          overlayColor: p.focusRing.withValues(alpha: 0.12),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceInput,
        isDense: true,
        hintStyle: text.bodyMedium?.copyWith(color: p.textTertiary),
        prefixIconColor: p.textTertiary,
        suffixIconColor: p.textTertiary,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 13 : 9,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
          borderSide: BorderSide(color: p.focusRing, width: 2),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.progressTrack,
        circularTrackColor: p.progressTrack,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.accent,
        inactiveTrackColor: p.progressTrack,
        thumbColor: p.accent,
        overlayColor: p.accent.withValues(alpha: 0.16),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2A303C),
        contentTextStyle: text.bodyMedium?.copyWith(
          color: const Color(0xFFF5F7FA),
        ),
        actionTextColor: KekysPalette.dark.accent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF3A4252)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KekysSpace.radiusPanel),
          side: BorderSide(color: p.border),
        ),
        titleTextStyle: text.titleMedium,
        contentTextStyle: text.bodyMedium?.copyWith(color: p.textSecondary),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: const Color(0xFF2A303C),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF3A4252)),
        ),
        textStyle: text.bodySmall?.copyWith(color: const Color(0xFFF5F7FA)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          p.textTertiary.withValues(alpha: 0.45),
        ),
        radius: const Radius.circular(6),
        thickness: WidgetStatePropertyAll(compact ? 4 : 6),
      ),
    );
  }

  static TextTheme _textTheme(KekysPalette p, bool compact) {
    TextStyle s(double size, FontWeight weight, double height, Color color) =>
        TextStyle(
          fontSize: size,
          fontWeight: weight,
          height: height,
          color: color,
          letterSpacing: 0,
        );

    final primary = FontWeight.w700;
    if (compact) {
      // 手机：正文 16（介于 iOS 默认 17 与信息密度之间），最小 12 ≥ 11 下限。
      return TextTheme(
        displayLarge: s(34, primary, 1.2, p.textPrimary),
        displayMedium: s(30, primary, 1.2, p.textPrimary),
        displaySmall: s(26, primary, 1.25, p.textPrimary),
        headlineLarge: s(24, primary, 1.3, p.textPrimary),
        headlineMedium: s(22, primary, 1.3, p.textPrimary),
        headlineSmall: s(20, FontWeight.w700, 1.3, p.textPrimary),
        titleLarge: s(22, primary, 1.3, p.textPrimary),
        titleMedium: s(19, primary, 1.35, p.textPrimary),
        titleSmall: s(15.5, FontWeight.w600, 1.35, p.textPrimary),
        bodyLarge: s(16, FontWeight.w400, 1.6, p.textPrimary),
        bodyMedium: s(15, FontWeight.w400, 1.55, p.textSecondary),
        bodySmall: s(13, FontWeight.w400, 1.45, p.textTertiary),
        labelLarge: s(15, FontWeight.w600, 1.25, p.textPrimary),
        labelMedium: s(14.5, FontWeight.w500, 1.25, p.textSecondary),
        labelSmall: s(12, FontWeight.w500, 1.3, p.textTertiary),
      );
    }
    // 桌面：默认 13.5（macOS 默认 13），最小 11.5 ≥ 10 下限。
    return TextTheme(
      displayLarge: s(28, primary, 1.2, p.textPrimary),
      displayMedium: s(25, primary, 1.2, p.textPrimary),
      displaySmall: s(22, primary, 1.25, p.textPrimary),
      headlineLarge: s(22, primary, 1.3, p.textPrimary),
      headlineMedium: s(20, primary, 1.3, p.textPrimary),
      headlineSmall: s(18, FontWeight.w700, 1.3, p.textPrimary),
      titleLarge: s(19, primary, 1.3, p.textPrimary),
      titleMedium: s(17, primary, 1.35, p.textPrimary),
      titleSmall: s(14, FontWeight.w600, 1.35, p.textPrimary),
      bodyLarge: s(14.5, FontWeight.w400, 1.6, p.textPrimary),
      bodyMedium: s(13.5, FontWeight.w400, 1.55, p.textSecondary),
      bodySmall: s(12.5, FontWeight.w400, 1.45, p.textTertiary),
      labelLarge: s(13.5, FontWeight.w600, 1.25, p.textPrimary),
      labelMedium: s(13.5, FontWeight.w500, 1.25, p.textSecondary),
      labelSmall: s(11.5, FontWeight.w500, 1.3, p.textTertiary),
    );
  }
}

/// 播放器页固定使用深色影厅色板（覆盖在视频上的控制层不随系统深浅色变化）。
const KekysPalette kPlayerPalette = KekysPalette.dark;

/// 系统状态栏 / 导航栏样式（Android 边到边显示时跟随主题深浅）。
SystemUiOverlayStyle systemUiStyleFor(KekysPalette p) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: p.isDark ? Brightness.light : Brightness.dark,
  statusBarBrightness: p.isDark ? Brightness.dark : Brightness.light,
  systemNavigationBarColor: p.bg,
  systemNavigationBarIconBrightness: p.isDark
      ? Brightness.light
      : Brightness.dark,
);