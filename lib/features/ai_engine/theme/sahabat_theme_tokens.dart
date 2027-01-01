import 'package:flutter/material.dart';

@immutable
class SahabatThemeTokens extends ThemeExtension<SahabatThemeTokens> {
  const SahabatThemeTokens({required this.canvas, required this.surface, required this.elevated,
    required this.border, required this.ink, required this.muted, required this.accent,
    required this.userBubble, required this.success, required this.warning, required this.danger});
  final Color canvas, surface, elevated, border, ink, muted, accent, userBubble, success, warning, danger;

  static const light = SahabatThemeTokens(
    canvas: Color(0xFFFAF9F6), surface: Color(0xFFFFFFFF), elevated: Color(0xFFF3F2EE),
    border: Color(0x14000000), ink: Color(0xFF20211F), muted: Color(0xFF777A75),
    accent: Color(0xFF1767B1), userBubble: Color(0xFFF0F1EF),
    success: Color(0xFF23845B), warning: Color(0xFF9B6B19), danger: Color(0xFFB64B4B));
  static const dark = SahabatThemeTokens(
    canvas: Color(0xFF171918), surface: Color(0xFF1D201F), elevated: Color(0xFF252927),
    border: Color(0x19FFFFFF), ink: Color(0xFFECEFEB), muted: Color(0xFF9CA49E),
    accent: Color(0xFF78AEE5), userBubble: Color(0xFF292E2B),
    success: Color(0xFF72C69A), warning: Color(0xFFE2B66E), danger: Color(0xFFE58C8C));

  static SahabatThemeTokens of(BuildContext context) =>
      Theme.of(context).extension<SahabatThemeTokens>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  SahabatThemeTokens copyWith({Color? canvas, Color? surface, Color? elevated, Color? border,
    Color? ink, Color? muted, Color? accent, Color? userBubble, Color? success,
    Color? warning, Color? danger}) => SahabatThemeTokens(
      canvas: canvas ?? this.canvas, surface: surface ?? this.surface, elevated: elevated ?? this.elevated,
      border: border ?? this.border, ink: ink ?? this.ink, muted: muted ?? this.muted,
      accent: accent ?? this.accent, userBubble: userBubble ?? this.userBubble,
      success: success ?? this.success, warning: warning ?? this.warning, danger: danger ?? this.danger);

  @override
  SahabatThemeTokens lerp(ThemeExtension<SahabatThemeTokens>? other, double t) {
    if (other is! SahabatThemeTokens) return this;
    return SahabatThemeTokens(canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!, elevated: Color.lerp(elevated, other.elevated, t)!,
      border: Color.lerp(border, other.border, t)!, ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!, accent: Color.lerp(accent, other.accent, t)!,
      userBubble: Color.lerp(userBubble, other.userBubble, t)!, success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!, danger: Color.lerp(danger, other.danger, t)!);
  }
}
