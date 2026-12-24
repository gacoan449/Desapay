import 'package:flutter/material.dart';

import 'app_tokens.dart';

/// Tema global DesaPay. Warna brand hanya bersumber dari WarnaDesaPay.
class TemaDesaPay {
  static ThemeData get lightTheme => buildTheme(
    brightness: Brightness.light,
    tokens: AppTokens.light,
  );

  static ThemeData get darkTheme => buildTheme(
    brightness: Brightness.dark,
    tokens: AppTokens.dark,
  );

  static ThemeData buildTheme({
    required Brightness brightness,
    required AppTokens tokens,
  }) {
    final isDark = brightness == Brightness.dark;
    final onPrimary = isDark ? const Color(0xFF071326) : Colors.white;
    final scheme = ColorScheme.fromSeed(
      seedColor: tokens.primary,
      brightness: brightness,
      primary: tokens.primary,
      onPrimary: onPrimary,
      secondary: tokens.secondary,
      surface: tokens.surface,
      onSurface: tokens.textMain,
      error: tokens.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      primaryColor: tokens.primary,
      scaffoldBackgroundColor: tokens.background,
      splashFactory: InkRipple.splashFactory,
      extensions: <ThemeExtension<dynamic>>[tokens],
      textTheme: tokens.typography.apply(
        bodyColor: tokens.textMain,
        displayColor: tokens.textMain,
      ),
      dividerColor: tokens.border,
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? tokens.background : tokens.primary,
        foregroundColor: isDark ? tokens.secondary : Colors.white,
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: isDark ? tokens.secondary : Colors.white,
          letterSpacing: 0.4,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: tokens.primary,
          foregroundColor: onPrimary,
          minimumSize: const Size(double.infinity, 54),
          elevation: 0,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radiusLarge),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: tokens.surface,
        elevation: 0,
        surfaceTintColor: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusCard),
          side: isDark
              ? const BorderSide(color: Color(0xFF4D4122), width: 0.9)
              : BorderSide.none,
        ),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.field,
        contentPadding: const EdgeInsets.symmetric(
          vertical: 18,
          horizontal: 20,
        ),
        hintStyle: TextStyle(
          color: tokens.textSub,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        labelStyle: TextStyle(color: tokens.textSub, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMedium),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMedium),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMedium),
          borderSide: BorderSide(color: tokens.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMedium),
          borderSide: BorderSide(color: tokens.danger, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMedium),
          borderSide: BorderSide(color: tokens.danger, width: 1.5),
        ),
      ),
    );
  }
}
