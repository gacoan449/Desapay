import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desapay/features/ai_chat/sahabat_desapay_page.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_composer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SahabatDesaPayPage renders the complete empty chat body without layout errors',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final frameworkErrors = <FlutterErrorDetails>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = frameworkErrors.add;
    addTearDown(() => FlutterError.onError = previousOnError);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: SahabatDesaPayPage(
          enableBackgroundServices: false,
          chatBanners: Stream.value(const []),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Halo, Sahabat DesaPay!'), findsOneWidget);
    expect(find.text('Mulai cepat'), findsOneWidget);
    expect(find.byType(SahabatComposer), findsOneWidget);
    expect(find.byTooltip('Menu'), findsOneWidget);
    expect(find.text('Gratis'), findsOneWidget);
    expect(frameworkErrors, isEmpty,
        reason: 'The full Sahabat page must not throw Flutter framework/layout errors.');
    expect(tester.takeException(), isNull);
  });
}
