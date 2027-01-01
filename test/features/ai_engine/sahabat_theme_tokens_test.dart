import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_engine/theme/sahabat_theme_tokens.dart';

void main() {
  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('theme fallback resolves $brightness Sahabat tokens', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Builder(
          builder: (context) {
            final tokens = SahabatThemeTokens.of(context);
            return Scaffold(
              key: const ValueKey('sahabat-token-scaffold'),
              backgroundColor: tokens.canvas,
              body: ColoredBox(
                key: const ValueKey('sahabat-token-surface'),
                color: tokens.surface,
                child: Text(
                  'Sahabat',
                  key: const ValueKey('sahabat-token-text'),
                  style: TextStyle(color: tokens.textPrimary),
                ),
              ),
            );
          },
        ),
      ));

      final expected =
          brightness == Brightness.dark
              ? SahabatThemeTokens.dark
              : SahabatThemeTokens.light;
      final scaffold = tester.widget<Scaffold>(find.byKey(const ValueKey('sahabat-token-scaffold')));
      final coloredBox = tester.widget<ColoredBox>(find.byKey(const ValueKey('sahabat-token-surface')));
      final text = tester.widget<Text>(find.byKey(const ValueKey('sahabat-token-text')));

      expect(scaffold.backgroundColor, expected.canvas);
      expect(coloredBox.color, expected.surface);
      expect((text.style as TextStyle).color, expected.textPrimary);
    });
  }

  test('copyWith preserves new tokens and legacy aliases', () {
    const customInk = Color(0xFF123456);
    const customSurface = Color(0xFF654321);

    final updated = SahabatThemeTokens.light.copyWith(
      ink: customInk,
      surfaceElevated: customSurface,
    );

    expect(updated.textPrimary, customInk);
    expect(updated.ink, customInk);
    expect(updated.surfaceElevated, customSurface);
    expect(updated.elevated, customSurface);
  });

  test('lerp interpolates the visual contract', () {
    final middle = SahabatThemeTokens.light.lerp(
      SahabatThemeTokens.dark,
      .5,
    )!;

    expect(middle.canvas, Color.lerp(
      SahabatThemeTokens.light.canvas,
      SahabatThemeTokens.dark.canvas,
      .5,
    ));
    expect(middle.textPrimary, Color.lerp(
      SahabatThemeTokens.light.textPrimary,
      SahabatThemeTokens.dark.textPrimary,
      .5,
    ));
  });
}
