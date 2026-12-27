import 'package:flutter/material.dart';

import 'warna.dart';

/// Design tokens global DesaPay. Gunakan melalui Theme.of(context).extension<AppTokens>().
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  final Color primary, secondary, background, surface, field;
  final Color textMain, textSub, success, danger, warning, border, shadow;
  final double radiusSmall, radiusMedium, radiusLarge, radiusCard;
  final double spaceXs, spaceSm, spaceMd, spaceLg, spaceXl;
  final TextTheme typography;
  final List<BoxShadow> shadowCard;
  final List<BoxShadow> shadowElevated;

  /// Branded gradients reused by the mini-game HUD and reward surfaces.
  LinearGradient get goldAccentGradient => const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFD36B), Color(0xFFFF9F1C)],
  );

  LinearGradient get promoWarmGradient => const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF9F1C), Color(0xFFFF6D00)],
  );

  const AppTokens({
    required this.primary,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.field,
    required this.textMain,
    required this.textSub,
    required this.success,
    required this.danger,
    required this.warning,
    required this.border,
    required this.shadow,
    required this.typography,
    required this.shadowCard,
    required this.shadowElevated,
    this.radiusSmall = 8,
    this.radiusMedium = 14,
    this.radiusLarge = 18,
    this.radiusCard = 20,
    this.spaceXs = 4,
    this.spaceSm = 8,
    this.spaceMd = 16,
    this.spaceLg = 24,
    this.spaceXl = 32,
  });

  static const TextTheme _typography = TextTheme(
    displayLarge: TextStyle(fontSize: 32, height: 1.2, fontWeight: FontWeight.w800),
    displayMedium: TextStyle(fontSize: 28, height: 1.2, fontWeight: FontWeight.w800),
    headlineLarge: TextStyle(fontSize: 24, height: 1.25, fontWeight: FontWeight.w700),
    headlineMedium: TextStyle(fontSize: 20, height: 1.3, fontWeight: FontWeight.w700),
    titleLarge: TextStyle(fontSize: 18, height: 1.35, fontWeight: FontWeight.w700),
    titleMedium: TextStyle(fontSize: 16, height: 1.4, fontWeight: FontWeight.w600),
    titleSmall: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600),
    bodyLarge: TextStyle(fontSize: 16, height: 1.5),
    bodyMedium: TextStyle(fontSize: 14, height: 1.45),
    bodySmall: TextStyle(fontSize: 12, height: 1.4),
    labelLarge: TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w700),
    labelMedium: TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w600),
    labelSmall: TextStyle(fontSize: 11, height: 1.2, fontWeight: FontWeight.w600),
  );

  static const light = AppTokens(
    primary: WarnaDesaPay.primary, secondary: WarnaDesaPay.secondary,
    background: WarnaDesaPay.lightBg, surface: WarnaDesaPay.lightCard,
    field: WarnaDesaPay.lightField, textMain: WarnaDesaPay.textMain,
    textSub: WarnaDesaPay.textSub, success: WarnaDesaPay.success,
    danger: WarnaDesaPay.danger, warning: WarnaDesaPay.warning,
    border: WarnaDesaPay.lightBorder, shadow: WarnaDesaPay.shadow,
    typography: _typography,
    shadowCard: [BoxShadow(color: WarnaDesaPay.shadowSoft, blurRadius: 12, offset: Offset(0, 4))],
    shadowElevated: [BoxShadow(color: WarnaDesaPay.shadowSoft, blurRadius: 22, offset: Offset(0, 10))],
  );

  static const dark = AppTokens(
    primary: WarnaDesaPay.primary, secondary: WarnaDesaPay.secondary,
    background: WarnaDesaPay.darkBg, surface: WarnaDesaPay.darkCard,
    field: WarnaDesaPay.darkField, textMain: WarnaDesaPay.textDarkMain,
    textSub: WarnaDesaPay.textDarkSub, success: WarnaDesaPay.success,
    danger: WarnaDesaPay.danger, warning: WarnaDesaPay.warning,
    border: WarnaDesaPay.darkBorder, shadow: WarnaDesaPay.shadow,
    typography: _typography,
    shadowCard: [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
    shadowElevated: [BoxShadow(color: Color(0x44000000), blurRadius: 22, offset: Offset(0, 10))],
  );

  @override
  AppTokens copyWith({
    Color? primary, Color? secondary, Color? background, Color? surface,
    Color? field, Color? textMain, Color? textSub, Color? success,
    Color? danger, Color? warning, Color? border, Color? shadow,
    double? radiusSmall, double? radiusMedium, double? radiusLarge,
    double? radiusCard, double? spaceXs, double? spaceSm, double? spaceMd,
    double? spaceLg, double? spaceXl, TextTheme? typography,
    List<BoxShadow>? shadowCard, List<BoxShadow>? shadowElevated,
  }) => AppTokens(
    primary: primary ?? this.primary, secondary: secondary ?? this.secondary,
    background: background ?? this.background, surface: surface ?? this.surface,
    field: field ?? this.field, textMain: textMain ?? this.textMain,
    textSub: textSub ?? this.textSub, success: success ?? this.success,
    danger: danger ?? this.danger, warning: warning ?? this.warning,
    border: border ?? this.border, shadow: shadow ?? this.shadow,
    radiusSmall: radiusSmall ?? this.radiusSmall,
    radiusMedium: radiusMedium ?? this.radiusMedium,
    radiusLarge: radiusLarge ?? this.radiusLarge,
    radiusCard: radiusCard ?? this.radiusCard,
    spaceXs: spaceXs ?? this.spaceXs, spaceSm: spaceSm ?? this.spaceSm,
    spaceMd: spaceMd ?? this.spaceMd, spaceLg: spaceLg ?? this.spaceLg,
    spaceXl: spaceXl ?? this.spaceXl,
    typography: typography ?? this.typography,
    shadowCard: shadowCard ?? this.shadowCard,
    shadowElevated: shadowElevated ?? this.shadowElevated,
  );

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      primary: Color.lerp(primary, other.primary, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      field: Color.lerp(field, other.field, t)!,
      textMain: Color.lerp(textMain, other.textMain, t)!,
      textSub: Color.lerp(textSub, other.textSub, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      border: Color.lerp(border, other.border, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      radiusSmall: _lerp(radiusSmall, other.radiusSmall, t),
      radiusMedium: _lerp(radiusMedium, other.radiusMedium, t),
      radiusLarge: _lerp(radiusLarge, other.radiusLarge, t),
      radiusCard: _lerp(radiusCard, other.radiusCard, t),
      spaceXs: _lerp(spaceXs, other.spaceXs, t),
      spaceSm: _lerp(spaceSm, other.spaceSm, t),
      spaceMd: _lerp(spaceMd, other.spaceMd, t),
      spaceLg: _lerp(spaceLg, other.spaceLg, t),
      spaceXl: _lerp(spaceXl, other.spaceXl, t),
      typography: TextTheme.lerp(typography, other.typography, t),
      shadowCard: BoxShadow.lerpList(shadowCard, other.shadowCard, t) ?? const [],
      shadowElevated: BoxShadow.lerpList(shadowElevated, other.shadowElevated, t) ?? const [],
    );
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}
