import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/home/models/home_menu.dart';
import 'package:desapay/features/home/models/home_banner.dart';
import 'package:desapay/features/home/rendering/home_block_registry.dart';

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

    test('menolak menu tanpa target dan menyediakan fallback 25 menu', () {
      expect(() => HomeMenu.fromMap({'title':'A'}), throwsFormatException);
      expect(HomeMenuDefaults.build(), hasLength(25));
      expect(HomeMenuIconRegistry.resolve('missing'), Icons.grid_view_rounded);
    });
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

    test('menolak URL gambar atau judul kosong', () {
      expect(() => HomeBanner.fromMap({'title':'Promo'}), throwsFormatException);
    });
  });

  test('registry hanya menerima sepuluh tipe blok resmi', () {
    final registry = HomeBlockRegistry.withDefaults(builders: {
      'saldo_card': (_, __) => const SizedBox(),
      'banner_carousel': (_, __) => const SizedBox(),
      'unknown': (_, __) => const SizedBox(),
    });
    expect(registry.supportedTypes, contains('saldo_card'));
    expect(registry.supportedTypes, contains('banner_carousel'));
    expect(registry.supportedTypes, isNot(contains('unknown')));
  });
}
