import 'package:flutter/material.dart';

import 'app_tokens.dart';
import 'warna.dart';

/// Tema global DesaPay. Warna brand hanya bersumber dari WarnaDesaPay.
class TemaDesaPay {
  static ThemeData get lightTheme => _buildTheme(
    brightness: Brightness.light,
    tokens: AppTokens.light,
  );

  static ThemeData get darkTheme => _buildTheme(
    brightness: Brightness.dark,
    tokens: AppTokens.dark,
  );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required AppTokens tokens,
  }) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: WarnaDesaPay.primary,
      brightness: brightness,
      primary: tokens.primary,
      onPrimary: Colors.white,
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
        backgroundColor: isDark ? tokens.surface : tokens.primary,
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Colors.white,
          letterSpacing: 0.3,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: tokens.primary,
          foregroundColor: Colors.white,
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
