import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/home/models/home_block.dart';

void main() {
  group('HomeBlock.fromMap', () {
    test('membaca field utama dan memakai documentId sebagai fallback id', () {
      final block = HomeBlock.fromMap(
        {
          'type': 'banner_carousel',
          'enabled': false,
          'order': 4.8,
          'config': {'title': 'Promo'},
        },
        documentId: 'banner-1',
      );

      expect(block.id, 'banner-1');
      expect(block.type, 'banner_carousel');
      expect(block.enabled, isFalse);
      expect(block.order, 4);
      expect(block.config['title'], 'Promo');
    });

    test('menolak blok tanpa id atau type', () {
      expect(
        () => HomeBlock.fromMap({'type': 'saldo_card'}),
        throwsFormatException,
      );
      expect(
        () => HomeBlock.fromMap({'id': 'saldo-1'}),
        throwsFormatException,
      );
    });
  });

  group('HomeBlock visibility', () {
    final now = DateTime.utc(2026, 12, 14, 8);

    test('menghormati enabled dan rentang jadwal', () {
      final block = HomeBlock.fromMap({
        'id': 'promo-1',
        'type': 'flash_promo',
        'enabled': true,
        'startAt': '2026-12-14T07:00:00Z',
        'endAt': '2026-12-14T09:00:00Z',
      });

      expect(block.isAvailableAt(now), isTrue);
      expect(
        block.isAvailableAt(DateTime.utc(2026, 12, 14, 6)),
        isFalse,
      );
      expect(
        block.isAvailableAt(DateTime.utc(2026, 12, 14, 9)),
        isFalse,
      );
    });

    test('audience default tampil untuk semua pengguna', () {
      final block = HomeBlock.fromMap({
        'id': 'banner-1',
        'type': 'banner_carousel',
      });

      expect(
        block.matchesAudience(
          isNewUser: false,
          isKycPending: false,
          memberLevel: 'Silver',
        ),
        isTrue,
      );
    });

    test('mendukung segmen pengguna baru, KYC pending, dan level member', () {
      final newUser = HomeBlock.fromMap({
        'id': 'new',
        'type': 'quick_actions',
        'audience': 'new_user',
      });
      final kycPending = HomeBlock.fromMap({
        'id': 'kyc',
        'type': 'quick_actions',
        'audience': {'segment': 'kyc_pending'},
      });
      final goldOnly = HomeBlock.fromMap({
        'id': 'gold',
        'type': 'voucher_strip',
        'audience': {'segment': 'member_level', 'levels': ['Gold', 'Platinum']},
      });

      expect(
        newUser.matchesAudience(
          isNewUser: true,
          isKycPending: false,
          memberLevel: 'Silver',
        ),
        isTrue,
      );
      expect(
        kycPending.matchesAudience(
          isNewUser: false,
          isKycPending: true,
          memberLevel: 'Silver',
        ),
        isTrue,
      );
      expect(
        goldOnly.matchesAudience(
          isNewUser: false,
          isKycPending: false,
          memberLevel: 'Gold',
        ),
        isTrue,
      );
      expect(
        goldOnly.matchesAudience(
          isNewUser: false,
          isKycPending: false,
          memberLevel: 'Silver',
        ),
        isFalse,
      );
    });

    test('segmen yang tidak dikenal tidak ditampilkan', () {
      final block = HomeBlock.fromMap({
        'id': 'unknown',
        'type': 'banner_carousel',
        'audience': 'unknown_segment',
      });

      expect(
        block.matchesAudience(
          isNewUser: false,
          isKycPending: false,
          memberLevel: 'Silver',
        ),
        isFalse,
      );
    });
  });

  test('default layout menyediakan seluruh dua belas blok terurut', () {
    final layout = HomeLayout.defaultLayout();
    expect(layout.blocks, hasLength(12));
    expect(layout.blocks.first.type, 'saldo_card');
    expect(layout.blocks.map((block) => block.type), contains('flash_promo'));
    expect(layout.blocks.last.type, 'voucher_strip');
  });

  group('HomeLayout.fromMap', () {
    test('mengurutkan blok dan mengabaikan konfigurasi yang rusak', () {
      final layout = HomeLayout.fromMap({
        'version': 3,
        'live': {
          'blocks': [
            {'id': 'last', 'type': 'footer_cs', 'order': 20},
            {'id': 'first', 'type': 'saldo_card', 'order': 1},
            {'id': 'broken'},
            'not-a-map',
          ],
        },
      });

      expect(layout.version, 3);
      expect(layout.blocks.map((block) => block.id).toList(), [
        'first',
        'last',
      ]);
    });
  });
}
