import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desapay/screens/ppob/ppob_generic_screen.dart';

const categories = <String>[
  'Pulsa',
  'Paket Data',
  'PLN',
  'E-Money',
  'Streaming',
];

void configureNarrowViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget buildScreen(
  String category,
  Future<List<Map<String, dynamic>>> Function() loader,
) {
  return MediaQuery(
    data: const MediaQueryData(
      size: Size(320, 568),
      textScaler: TextScaler.linear(1.3),
    ),
    child: MaterialApp(
      home: PpobGenericScreen(
        kategori: category,
        productLoader: loader,
      ),
    ),
  );
}

Map<String, dynamic> demoProduct(String category) => {
      'sku': 'DEMO-001',
      'name': 'Nama Produk Demo',
      'brand': 'Operator Demo',
      'category': category,
      'selling_price': 11500,
      'active': true,
      'providerAvailable': true,
    };

void main() {
  for (final category in categories) {
    testWidgets('$category: keadaan kosong berbeda dari error dan dapat dicoba ulang',
        (tester) async {
      configureNarrowViewport(tester);
      var attempts = 0;
      await tester.pumpWidget(buildScreen(category, () async {
        attempts++;
        if (attempts == 1) throw StateError('offline');
        return <Map<String, dynamic>>[];
      }));
      await tester.pumpAndSettle();

      expect(find.text('Gagal memuat produk'), findsOneWidget);
      expect(find.text('Produk belum tersedia'), findsNothing);
      expect(find.text('Coba lagi'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Coba lagi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Coba lagi'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.text('Produk belum tersedia'), findsOneWidget);
      expect(find.text('Gagal memuat produk'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$category: ringkasan pembayaran tetap terbaca pada layar 360px',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            home: PpobGenericScreen(
              kategori: category,
              productLoader: () async => [demoProduct(category)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Nama Produk Demo'));
      await tester.pumpAndSettle();

      expect(find.text('Total Pembayaran'), findsOneWidget);
      expect(find.text('Rp 11.500'), findsOneWidget);
      expect(tester.getSize(find.text('Total Pembayaran')).width,
          greaterThan(80));
      expect(tester.takeException(), isNull);
    });

    testWidgets('$category: menampilkan satu produk pada layar 320x568',
        (tester) async {
      configureNarrowViewport(tester);

      await tester.pumpWidget(buildScreen(category, () async => [
            demoProduct(category),
          ]));
      await tester.pumpAndSettle();

      expect(find.text('Nama Produk Demo'), findsOneWidget);
      expect(find.textContaining('Rp'), findsWidgets);
      expect(find.text('Produk belum tersedia'), findsNothing);
      expect(find.text('Gagal memuat produk'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
