import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'warna.dart';

/// Design tokens DesaPay. Semua nilai visual global berada di satu tempat.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  final Color primary;
  final Color secondary;
  final Color background;
  final Color surface;
  final Color field;
  final Color textMain;
  final Color textSub;
  final Color success;
  final Color danger;
  final Color warning;
  final Color border;
  final Color shadow;

  final double radiusSmall;
  final double radiusMedium;
  final double radiusLarge;
  final double radiusCard;

  final double spaceXs;
  final double spaceSm;
  final double spaceMd;
  final double spaceLg;
  final double spaceXl;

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

  static const light = AppTokens(
    primary: WarnaDesaPay.primary,
    secondary: WarnaDesaPay.secondary,
    background: WarnaDesaPay.lightBg,
    surface: WarnaDesaPay.lightCard,
    field: WarnaDesaPay.lightField,
    textMain: WarnaDesaPay.textMain,
    textSub: WarnaDesaPay.textSub,
    success: WarnaDesaPay.success,
    danger: WarnaDesaPay.danger,
    warning: WarnaDesaPay.warning,
    border: WarnaDesaPay.lightBorder,
    shadow: WarnaDesaPay.shadow,
  );

  static const dark = AppTokens(
    primary: WarnaDesaPay.primary,
    secondary: WarnaDesaPay.secondary,
    background: WarnaDesaPay.darkBg,
    surface: WarnaDesaPay.darkCard,
    field: WarnaDesaPay.darkField,
    textMain: WarnaDesaPay.textDarkMain,
    textSub: WarnaDesaPay.textDarkSub,
    success: WarnaDesaPay.success,
    danger: WarnaDesaPay.danger,
    warning: WarnaDesaPay.warning,
    border: WarnaDesaPay.darkBorder,
    shadow: WarnaDesaPay.shadow,
  );

  @override
  AppTokens copyWith({
    Color? primary,
    Color? secondary,
    Color? background,
    Color? surface,
    Color? field,
    Color? textMain,
    Color? textSub,
    Color? success,
    Color? danger,
    Color? warning,
    Color? border,
    Color? shadow,
    double? radiusSmall,
    double? radiusMedium,
    double? radiusLarge,
    double? radiusCard,
    double? spaceXs,
    double? spaceSm,
    double? spaceMd,
    double? spaceLg,
    double? spaceXl,
  }) => AppTokens(
    primary: primary ?? this.primary,
    secondary: secondary ?? this.secondary,
    background: background ?? this.background,
    surface: surface ?? this.surface,
    field: field ?? this.field,
    textMain: textMain ?? this.textMain,
    textSub: textSub ?? this.textSub,
    success: success ?? this.success,
    danger: danger ?? this.danger,
    warning: warning ?? this.warning,
    border: border ?? this.border,
    shadow: shadow ?? this.shadow,
    radiusSmall: radiusSmall ?? this.radiusSmall,
    radiusMedium: radiusMedium ?? this.radiusMedium,
    radiusLarge: radiusLarge ?? this.radiusLarge,
    radiusCard: radiusCard ?? this.radiusCard,
    spaceXs: spaceXs ?? this.spaceXs,
    spaceSm: spaceSm ?? this.spaceSm,
    spaceMd: spaceMd ?? this.spaceMd,
    spaceLg: spaceLg ?? this.spaceLg,
    spaceXl: spaceXl ?? this.spaceXl,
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
      radiusSmall: lerpDouble(radiusSmall, other.radiusSmall, t)!,
      radiusMedium: lerpDouble(radiusMedium, other.radiusMedium, t)!,
      radiusLarge: lerpDouble(radiusLarge, other.radiusLarge, t)!,
      radiusCard: lerpDouble(radiusCard, other.radiusCard, t)!,
      spaceXs: lerpDouble(spaceXs, other.spaceXs, t)!,
      spaceSm: lerpDouble(spaceSm, other.spaceSm, t)!,
      spaceMd: lerpDouble(spaceMd, other.spaceMd, t)!,
      spaceLg: lerpDouble(spaceLg, other.spaceLg, t)!,
      spaceXl: lerpDouble(spaceXl, other.spaceXl, t)!,
    );
  }
}
