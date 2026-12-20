import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desapay/screens/ppob/ppob_generic_screen.dart';

void main() {
  Widget buildScreen(
    Future<List<Map<String, dynamic>>> Function() loader,
  ) {
    return MaterialApp(
      home: PpobGenericScreen(
        kategori: 'Pulsa',
        productLoader: loader,
      ),
    );
  }

  testWidgets('katalog PPOB membedakan kondisi kosong dari error', (tester) async {
    await tester.pumpWidget(buildScreen(() async => <Map<String, dynamic>>[]));
    await tester.pumpAndSettle();

    expect(find.text('Produk belum tersedia'), findsOneWidget);
    expect(find.text('Gagal memuat produk'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(buildScreen(() async {
      throw StateError('offline');
    }));
    await tester.pumpAndSettle();

    expect(find.text('Gagal memuat produk'), findsOneWidget);
    expect(find.text('Produk belum tersedia'), findsNothing);
    expect(find.text('Coba lagi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('katalog PPOB menampilkan satu produk aktif', (tester) async {
    await tester.pumpWidget(buildScreen(() async => [
      {
        'sku': 'TSEL10',
        'name': 'Pulsa Telkomsel 10.000',
        'brand': 'Telkomsel',
        'category': 'Pulsa',
        'selling_price': 11500,
        'active': true,
        'providerAvailable': true,
      },
    ]));
    await tester.pumpAndSettle();

    expect(find.text('Pulsa Telkomsel 10.000'), findsOneWidget);
    expect(find.textContaining('Rp'), findsWidgets);
    expect(find.text('Produk belum tersedia'), findsNothing);
    expect(find.text('Gagal memuat produk'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('aksi coba lagi memuat ulang katalog setelah error', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(buildScreen(() async {
      attempts++;
      if (attempts == 1) throw StateError('offline');
      return <Map<String, dynamic>>[];
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('Produk belum tersedia'), findsOneWidget);
    expect(find.text('Gagal memuat produk'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
