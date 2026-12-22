import 'package:flutter_test/flutter_test.dart';
import '../../../lib/features/home/models/home_banner.dart';

void main() {
  group('HomeBanner placement', () {
    test('legacy banner without placement remains a general banner', () {
      final banner = HomeBanner.fromMap({
        'id': 'legacy',
        'imageUrl': 'https://example.com/banner.webp',
        'title': 'Promo lama',
      });
      expect(banner.placement, 'all');
    });

    test('chat_ai placement permits a text-only slim banner', () {
      final banner = HomeBanner.fromMap({
        'id': 'chat-promo',
        'placement': 'chat_ai',
        'title': 'Promo khusus Sahabat',
        'badge': 'IKLAN',
        'target': 'screen:promo',
      });
      expect(banner.placement, 'chat_ai');
      expect(banner.imageUrl, isEmpty);
      expect(banner.target, 'screen:promo');
    });

    test('non-chat banner still requires a valid HTTPS image', () {
      expect(
        () => HomeBanner.fromMap({
          'id': 'home-no-image',
          'placement': 'home',
          'title': 'Banner tanpa gambar',
        }),
        throwsFormatException,
      );
    });
  });
}
