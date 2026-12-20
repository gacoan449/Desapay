import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desapay/models/transaksi.dart';
import 'package:desapay/config/app_tokens.dart';
import 'package:desapay/features/home/models/home_menu.dart';
import 'package:desapay/features/home/widgets/home_menu_grid.dart';
import 'package:desapay/screens/ppob/semua_layanan_screen.dart';
import 'package:desapay/screens/riwayat/riwayat_screen.dart';

void configureNarrowScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget narrowDarkApp(Widget child) => MediaQuery(
      data: const MediaQueryData(
        size: Size(320, 568),
        textScaler: TextScaler.linear(1.3),
      ),
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: child,
      ),
    );

double _linearChannel(int value) {
  final channel = value / 255;
  return channel <= 0.04045
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}

double _contrastRatio(Color first, Color second) {
  final firstLuminance = 0.2126 * _linearChannel(first.red) +
      0.7152 * _linearChannel(first.green) +
      0.0722 * _linearChannel(first.blue);
  final secondLuminance = 0.2126 * _linearChannel(second.red) +
      0.7152 * _linearChannel(second.green) +
      0.0722 * _linearChannel(second.blue);
  final lighter = firstLuminance > secondLuminance
      ? firstLuminance
      : secondLuminance;
  final darker = firstLuminance > secondLuminance
      ? secondLuminance
      : firstLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {

  testWidgets('HomeMenuGrid menampilkan error katalog dengan aksi coba lagi',
      (tester) async {
    configureNarrowScreen(tester);
    await tester.pumpWidget(narrowDarkApp(
      Scaffold(
        body: SingleChildScrollView(
          child: HomeMenuGrid(
            menus: Stream<List<HomeMenu>>.error(StateError('offline')),
            activeCategories: Future<Set<String>>.value(<String>{}),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Coba lagi'), findsOneWidget);
    expect(find.text('Belanjaku'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('token teks utama dan sekunder dark mode memiliki kontras minimal 4.5:1',
      () {
    final tokens = AppTokens.dark;
    for (final foreground in [tokens.textMain, tokens.textSub]) {
      for (final background in [tokens.background, tokens.surface]) {
        expect(
          _contrastRatio(foreground, background),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });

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
