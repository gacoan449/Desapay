import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/config/app_tokens.dart';
import 'package:desapay/config/theme_controller.dart';

void main() {
  test('darkTheme never inherits configured light background or surface', () {
    final controller = ThemeController.withConfiguredTokensForTest({
      'primary': '#FF00AA',
      'secondary': '#00CCFF',
      'background': '#FFFF00',
      'surface': '#00FF00',
      'textMain': '#101010',
      'success': '#00AA00',
      'warning': '#FFAA00',
      'danger': '#CC0000',
      'radiusCard': 7,
    });

    final darkTheme = controller.darkTheme;
    final tokens = darkTheme.extension<AppTokens>();

    expect(tokens, isNotNull);
    expect(darkTheme.brightness, Brightness.dark);
    expect(darkTheme.scaffoldBackgroundColor, AppTokens.dark.background);
    expect(darkTheme.colorScheme.surface, AppTokens.dark.surface);
    expect(tokens!.background, AppTokens.dark.background);
    expect(tokens.surface, AppTokens.dark.surface);
    expect(tokens.field, AppTokens.dark.field);
    expect(tokens.textMain, AppTokens.dark.textMain);
    expect(tokens.textSub, AppTokens.dark.textSub);
    expect(tokens.border, AppTokens.dark.border);
    expect(tokens.radiusCard, AppTokens.dark.radiusCard);

    // Only configured accent tokens may cross into dark mode, and only when
    // they retain the required 3:1 contrast against the dark background.
    expect(tokens.primary, const Color(0xFFFF00AA));
    expect(tokens.secondary, const Color(0xFF00CCFF));
    expect(tokens.success, const Color(0xFF00AA00));
    expect(tokens.warning, const Color(0xFFFFAA00));
    expect(tokens.danger, const Color(0xFFCC0000));
    controller.dispose();
  });

  test('low-contrast configured accents fall back to dark defaults', () {
    final controller = ThemeController.withConfiguredTokensForTest({
      'primary': '#121212',
      'secondary': '#121212',
      'success': '#121212',
      'warning': '#121212',
      'danger': '#121212',
    });

    final tokens = controller.darkTheme.extension<AppTokens>()!;
    expect(tokens.primary, AppTokens.dark.primary);
    expect(tokens.secondary, AppTokens.dark.secondary);
    expect(tokens.success, AppTokens.dark.success);
    expect(tokens.warning, AppTokens.dark.warning);
    expect(tokens.danger, AppTokens.dark.danger);
    controller.dispose();
  });
}
