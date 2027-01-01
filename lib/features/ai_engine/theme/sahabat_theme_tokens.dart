import 'package:flutter/material.dart';

@immutable
class SahabatThemeTokens extends ThemeExtension<SahabatThemeTokens> {
  const SahabatThemeTokens({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.composerBg,
    required this.borderHairline,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accentSoft,
    required this.userBubbleBg,
    required this.userBubbleText,
    required this.chipActiveBg,
    required this.chipActiveText,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color composerBg;
  final Color borderHairline;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color accentSoft;
  final Color userBubbleBg;
  final Color userBubbleText;
  final Color chipActiveBg;
  final Color chipActiveText;
  final Color success;
  final Color warning;
  final Color danger;

  // Legacy aliases keep existing Sahabat widgets source-compatible.
  Color get elevated => surfaceElevated;
  Color get border => borderHairline;
  Color get ink => textPrimary;
  Color get muted => textSecondary;
  Color get userBubble => userBubbleBg;

  static const light = SahabatThemeTokens(
    canvas: Color(0xFFFFFFFF),
    surface: Color(0xFFF7F7F8),
    surfaceElevated: Color(0xFFEEEFF2),
    composerBg: Color(0xFFF4F5F7),
    borderHairline: Color(0x14000000),
    textPrimary: Color(0xFF14171A),
    textSecondary: Color(0xFF5F6672),
    accent: Color(0xFF155EEF),
    accentSoft: Color(0x18155EEF),
    userBubbleBg: Color(0xFFF0F2F5),
    userBubbleText: Color(0xFF14171A),
    chipActiveBg: Color(0xFF14171A),
    chipActiveText: Color(0xFFFFFFFF),
    success: Color(0xFF23845B),
    warning: Color(0xFF9B6B19),
    danger: Color(0xFFB64B4B),
  );

  static const dark = SahabatThemeTokens(
    canvas: Color(0xFF111214),
    surface: Color(0xFF181A1F),
    surfaceElevated: Color(0xFF23262D),
    composerBg: Color(0xFF1E2026),
    borderHairline: Color(0x16FFFFFF),
    textPrimary: Color(0xFFECEEF2),
    textSecondary: Color(0xFF9AA3B2),
    accent: Color(0xFF4F8CFF),
    accentSoft: Color(0x244F8CFF),
    userBubbleBg: Color(0xFF262A33),
    userBubbleText: Color(0xFFF3F4F6),
    chipActiveBg: Color(0xFF2D313B),
    chipActiveText: Color(0xFFF3F4F6),
    success: Color(0xFF72C69A),
    warning: Color(0xFFE2B66E),
    danger: Color(0xFFE58C8C),
  );

  static SahabatThemeTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<SahabatThemeTokens>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  SahabatThemeTokens copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? composerBg,
    Color? borderHairline,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? accentSoft,
    Color? userBubbleBg,
    Color? userBubbleText,
    Color? chipActiveBg,
    Color? chipActiveText,
    Color? elevated,
    Color? border,
    Color? ink,
    Color? muted,
    Color? userBubble,
    Color? success,
    Color? warning,
    Color? danger,
  }) =>
      SahabatThemeTokens(
        canvas: canvas ?? this.canvas,
        surface: surface ?? this.surface,
        surfaceElevated: surfaceElevated ?? elevated ?? this.surfaceElevated,
        composerBg: composerBg ?? this.composerBg,
        borderHairline: borderHairline ?? border ?? this.borderHairline,
        textPrimary: textPrimary ?? ink ?? this.textPrimary,
        textSecondary: textSecondary ?? muted ?? this.textSecondary,
        accent: accent ?? this.accent,
        accentSoft: accentSoft ?? this.accentSoft,
        userBubbleBg: userBubbleBg ?? userBubble ?? this.userBubbleBg,
        userBubbleText: userBubbleText ?? this.userBubbleText,
        chipActiveBg: chipActiveBg ?? this.chipActiveBg,
        chipActiveText: chipActiveText ?? this.chipActiveText,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
      );

  @override
  SahabatThemeTokens lerp(ThemeExtension<SahabatThemeTokens>? other, double t) {
    if (other is! SahabatThemeTokens) return this;
    return SahabatThemeTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      composerBg: Color.lerp(composerBg, other.composerBg, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      userBubbleBg: Color.lerp(userBubbleBg, other.userBubbleBg, t)!,
      userBubbleText: Color.lerp(userBubbleText, other.userBubbleText, t)!,
      chipActiveBg: Color.lerp(chipActiveBg, other.chipActiveBg, t)!,
      chipActiveText: Color.lerp(chipActiveText, other.chipActiveText, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}
