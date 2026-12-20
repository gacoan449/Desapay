import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/config/tema.dart';
import 'package:desapay/widgets/ppob_bottom_payment_bar.dart';

void main() {
  testWidgets(
    'menjaga total pembayaran dan nominal horizontal pada lebar 360px',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: TemaDesaPay.lightTheme,
          home: const Scaffold(
            body: PpobBottomPaymentBar(
              amountLabel: 'Rp 0',
              isProcessing: false,
              onPressed: null,
            ),
          ),
        ),
      );

      final label = find.text('Total Pembayaran');
      final amount = find.text('Rp 0');
      final button = find.byType(ElevatedButton);

      expect(label, findsOneWidget);
      expect(amount, findsOneWidget);
      expect(button, findsOneWidget);

      final labelRect = tester.getRect(label);
      final amountRect = tester.getRect(amount);
      final buttonRect = tester.getRect(button);

      // Font metrics can vary slightly by Flutter/font version; assert the
      // text remains compact and vertically stacked rather than a fixed
      // pixel-perfect glyph height.
      expect(labelRect.height, lessThan(20));
      expect(amountRect.height, lessThan(28));
      expect(labelRect.top, lessThan(amountRect.top));
      expect(labelRect.left, lessThan(buttonRect.left));
      expect(amountRect.left, lessThan(buttonRect.left));
      expect(buttonRect.height, 48);
      expect(tester.takeException(), isNull);
    },
  );
}
