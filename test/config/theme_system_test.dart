import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/config/app_tokens.dart';
import 'package:desapay/config/tema.dart';
import 'package:desapay/config/theme_palette.dart';

void main() {
  group('ThemePalette.parseColor', () {
    test('membaca hex RGB dengan alpha penuh', () {
      expect(ThemePalette.parseColor('#0A55D6'), const Color(0xFF0A55D6));
    });

    test('membaca hex ARGB delapan digit', () {
      expect(ThemePalette.parseColor('0x800A55D6'), const Color(0x800A55D6));
    });

    test('membaca hex tanpa prefix', () {
      expect(ThemePalette.parseColor('00C4FF'), const Color(0xFF00C4FF));
    });

    test('menolak nilai warna yang tidak valid', () {
      expect(ThemePalette.parseColor(null), isNull);
      expect(ThemePalette.parseColor(123), isNull);
      expect(ThemePalette.parseColor('#12XZ89'), isNull);
      expect(ThemePalette.parseColor('#12345'), isNull);
    });
  });

  group('AppTokens dan TemaDesaPay', () {
    test('tema light dan dark memasang AppTokens', () {
      expect(TemaDesaPay.lightTheme.extension<AppTokens>(), isNotNull);
      expect(TemaDesaPay.darkTheme.extension<AppTokens>(), isNotNull);
      expect(TemaDesaPay.lightTheme.brightness, Brightness.light);
      expect(TemaDesaPay.darkTheme.brightness, Brightness.dark);
    });

    test('copyWith mengganti warna tanpa mengubah token lain', () {
      final updated = AppTokens.light.copyWith(primary: const Color(0xFF123456));
      expect(updated.primary, const Color(0xFF123456));
      expect(updated.secondary, AppTokens.light.secondary);
      expect(updated.radiusCard, AppTokens.light.radiusCard);
    });

    test('tema hasil build memakai warna primary dinamis', () {
      final theme = TemaDesaPay.buildTheme(
        brightness: Brightness.light,
        tokens: AppTokens.light.copyWith(primary: const Color(0xFF123456)),
      );
      expect(theme.colorScheme.primary, const Color(0xFF123456));
      expect(theme.primaryColor, const Color(0xFF123456));
    });
  });
}
