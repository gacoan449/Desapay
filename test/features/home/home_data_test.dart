import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/home/models/home_menu.dart';
import 'package:desapay/features/home/models/home_block.dart';
import 'package:desapay/features/home/models/home_banner.dart';
import 'package:desapay/features/home/rendering/home_block_registry.dart';
import 'package:desapay/features/home/widgets/home_layout_view.dart';
import 'package:desapay/features/home/widgets/home_menu_grid.dart';

void main() {
  group('HomeMenu', () {
    test('membaca konfigurasi menu Firestore dan warna HEX', () {
      final menu = HomeMenu.fromMap({
        'title': 'Top Up',
        'iconKey': 'wallet',
        'badgeColor': '#EAF3FF',
        'iconColor': '#0866D9',
        'target': 'ppob:E-Money',
        'order': 3,
        'enabled': true,
      }, documentId: 'wallet');
      expect(menu.id, 'wallet');
      expect(menu.badgeColor, const Color(0xFFEAF3FF));
      expect(menu.iconColor, const Color(0xFF0866D9));
      expect(menu.order, 3);
    });

    test('mendukung jadwal dan menolak imageUrl non-HTTPS', () {
      final start = DateTime.utc(2026, 12, 1);
      final end = DateTime.utc(2026, 12, 31);
      final menu = HomeMenu.fromMap({
        'title': 'Promo', 'target': 'screen:pulsa',
        'imageUrl': 'https://example.com/menu.png',
        'startAt': start.toIso8601String(),
        'endAt': end.toIso8601String(),
      }, documentId: 'promo');
      expect(menu.isAvailableAt(DateTime.utc(2026, 12, 15)), isTrue);
      expect(menu.isAvailableAt(DateTime.utc(2027, 1, 1)), isFalse);
      expect(() => HomeMenu.fromMap({
        'title': 'Bad', 'target': 'screen:pulsa', 'imageUrl': 'http://example.com/a.png',
      }), throwsFormatException);
    });

    test('kategori PPOB kosong disembunyikan, menu non-PPOB tetap tampil', () {
      final paketData = HomeMenu.fromMap({
        'id': 'paket-data',
        'title': 'Paket Data',
        'target': 'ppob:Data',
      });
      final semua = HomeMenu.fromMap({
        'id': 'semua',
        'title': 'Semua',
        'target': 'screen:semua_layanan',
      });
      expect(homeMenuHasActiveCategory(paketData, <String>{}), isFalse);
      expect(homeMenuHasActiveCategory(paketData, {'Paket Data'}), isTrue);
      expect(homeMenuHasActiveCategory(semua, <String>{}), isTrue);
    });

    test('menolak menu tanpa target dan fallback hanya berisi layanan yang didukung', () {
      expect(() => HomeMenu.fromMap({'title':'A'}), throwsFormatException);
      final defaults = HomeMenuDefaults.build();
      expect(defaults, hasLength(21));
      final ids = defaults.map((menu) => menu.id).toSet();
      expect(ids, isNot(contains('pln-pasca')));
      expect(ids, isNot(contains('pdam')));
      expect(ids, isNot(contains('bpjs')));
      expect(ids, isNot(contains('tv')));
      expect(ids, contains('semua'));
      expect(HomeMenuIconRegistry.resolve('missing'), Icons.grid_view_rounded);
    });
  });

  testWidgets('HomeMenuGrid menyaring kategori kosong dan membuka tujuan Semua', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 568),
          textScaler: TextScaler.linear(1.3),
        ),
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeMenuGrid(
                menus: Stream.value([
                HomeMenu.fromMap({
                  'id': 'paket-data',
                  'title': 'Paket Data',
                  'target': 'ppob:Data',
                }),
                HomeMenu.fromMap({
                  'id': 'semua',
                  'title': 'Semua',
                  'target': 'screen:semua_layanan',
                }),
              ]),
                activeCategories: Future.value(<String>{}),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Paket Data'), findsNothing);
    expect(find.text('Semua'), findsOneWidget);
    await tester.tap(find.text('Semua'));
    await tester.pumpAndSettle();
    expect(find.text('Semua Produk & Layanan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('HomeBanner', () {
    test('membaca banner dan fallback badge', () {
      final banner = HomeBanner.fromMap({
        'imageUrl': 'https://example.com/banner.png',
        'title': 'Promo',
        'order': 1,
      }, documentId: 'promo');
      expect(banner.id, 'promo');
      expect(banner.badge, 'DESAPAY');
      expect(banner.enabled, isTrue);
    });

    test('mendukung jadwal tayang banner', () {
      final banner = HomeBanner.fromMap({
        'imageUrl': 'https://example.com/banner.png',
        'title': 'Promo',
        'startAt': '2026-12-01T00:00:00Z',
        'endAt': '2026-12-31T23:59:59Z',
      }, documentId: 'promo');
      expect(banner.isAvailableAt(DateTime.utc(2026, 12, 15)), isTrue);
      expect(banner.isAvailableAt(DateTime.utc(2027, 1, 1)), isFalse);
    });

    test('menolak URL gambar atau judul kosong', () {
      expect(() => HomeBanner.fromMap({'title':'Promo'}), throwsFormatException);
    });
  });


  testWidgets('renderer menampilkan builder yang terdaftar dan menyaring audience', (tester) async {
    final registry = HomeBlockRegistry.withDefaults(builders: {
      'banner_carousel': (_, __) => const Text('BANNER_RENDERED'),
    });
    final visible = HomeBlock.fromMap({
      'id': 'banner-visible',
      'type': 'banner_carousel',
      'audience': 'new_user',
    });
    final hidden = HomeBlock.fromMap({
      'id': 'banner-hidden',
      'type': 'banner_carousel',
      'audience': 'kyc_pending',
    });

    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        HomeBlockRenderer(
          block: visible,
          registry: registry,
          isNewUser: true,
          isKycPending: false,
          memberLevel: 'Regular',
        ),
        HomeBlockRenderer(
          block: hidden,
          registry: registry,
          isNewUser: true,
          isKycPending: false,
          memberLevel: 'Regular',
        ),
      ]),
    ));

    expect(find.text('BANNER_RENDERED'), findsOneWidget);
  });


  testWidgets('HomeLayoutView mengikuti urutan Firestore dan menyembunyikan blok nonaktif',
      (tester) async {
    final layout = HomeLayout(
      version: 1,
      blocks: [
        const HomeBlock(
          id: 'menu',
          type: 'menu_grid',
          enabled: true,
          order: 20,
          config: {},
        ),
        const HomeBlock(
          id: 'banner',
          type: 'banner_carousel',
          enabled: true,
          order: 10,
          config: {},
        ),
        const HomeBlock(
          id: 'hidden',
          type: 'announcement',
          enabled: false,
          order: 30,
          config: {},
        ),
      ],
    );
    final registry = HomeBlockRegistry.withDefaults(builders: {
      'banner_carousel': (_, __) => const Text('BANNER_ORDER'),
      'menu_grid': (_, __) => const Text('MENU_ORDER'),
      'announcement': (_, __) => const Text('HIDDEN_ANNOUNCEMENT'),
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeLayoutView(
          layout: Stream<HomeLayout>.value(layout),
          registry: registry,
          isNewUser: false,
          isKycPending: false,
          memberLevel: 'regular',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('BANNER_ORDER'), findsOneWidget);
    expect(find.text('MENU_ORDER'), findsOneWidget);
    expect(find.text('HIDDEN_ANNOUNCEMENT'), findsNothing);
    expect(
      tester.getTopLeft(find.text('BANNER_ORDER')).dy,
      lessThan(tester.getTopLeft(find.text('MENU_ORDER')).dy),
    );
  });

  test('registry menerima dua belas tipe blok resmi', () {
    final registry = HomeBlockRegistry.withDefaults(builders: {
      'saldo_card': (_, __) => const SizedBox(),
      'banner_carousel': (_, __) => const SizedBox(),
      'unknown': (_, __) => const SizedBox(),
    });
    expect(registry.supportedTypes, contains('saldo_card'));
    expect(registry.supportedTypes, contains('banner_carousel'));
    expect(registry.supportedTypes, contains('flash_promo'));
    expect(registry.supportedTypes, contains('voucher_strip'));
    expect(HomeLayout.defaultLayout().blocks.map((block) => block.type), contains('flash_promo'));
    expect(HomeLayout.defaultLayout().blocks.map((block) => block.type), contains('voucher_strip'));
    expect(registry.supportedTypes, hasLength(12));
    expect(registry.supportedTypes, isNot(contains('unknown')));
  });
}
