import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/config/app_tokens.dart';
import 'package:desapay/config/theme_controller.dart';

void main() {
  test('darkTheme never inherits light background or surface tokens', () {
    final controller = ThemeController();
    final tokens = controller.darkTheme.extension<AppTokens>();

    expect(tokens, isNotNull);
    expect(tokens!.background, AppTokens.dark.background);
    expect(tokens.surface, AppTokens.dark.surface);
    expect(tokens.field, AppTokens.dark.field);
    expect(tokens.textMain, AppTokens.dark.textMain);
    expect(tokens.textSub, AppTokens.dark.textSub);
    expect(tokens.border, AppTokens.dark.border);
    expect(tokens.radiusCard, AppTokens.dark.radiusCard);
    controller.dispose();
  });
}
