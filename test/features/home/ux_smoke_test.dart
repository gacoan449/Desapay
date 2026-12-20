import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desapay/models/transaksi.dart';
import 'package:desapay/screens/ppob/semua_layanan_screen.dart';
import 'package:desapay/screens/riwayat/riwayat_screen.dart';

void configureNarrowScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget narrowDarkApp(Widget child) => MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: child,
      ),
    );

void main() {
  testWidgets('Semua Layanan tidak overflow pada layar 320x568 dan skala teks 1.3',
      (tester) async {
    configureNarrowScreen(tester);
    await tester.pumpWidget(narrowDarkApp(const SemuaLayananScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Semua Produk & Layanan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Detail transaksi tidak overflow pada layar kecil dan mode gelap',
      (tester) async {
    configureNarrowScreen(tester);
    const transaksi = Transaksi(
      id: 'dp-test-001',
      uid: 'test-user',
      kodeProduk: 'TSEL10',
      namaProduk: 'Pulsa Telkomsel 10.000',
      nomorTujuan: '081234567890',
      hargaNominal: 11500,
      refId: 'REF-001',
      status: StatusTransaksi.sukses,
      metodePembayaran: 'SALDO_UTAMA',
      serialNumber: 'SN-TEST-001',
    );

    await tester.pumpWidget(narrowDarkApp(
      const TransaksiDetailScreen(transaksi: transaksi),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Detail Transaksi'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('SN-TEST-001'), 180);
    expect(find.text('SN-TEST-001'), findsOneWidget);
    expect(find.text('Salin'), findsOneWidget);
    expect(find.text('Bagikan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
