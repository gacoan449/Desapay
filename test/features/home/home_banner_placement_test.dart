import 'package:flutter_test/flutter_test.dart';
import '../../../lib/features/home/models/home_banner.dart';

Map<String, dynamic> _banner({
  String id = 'banner-1',
  String imageUrl = 'https://example.com/banner.webp',
  String title = 'Promo DesaPay',
  bool enabled = true,
  String? startAt,
  String? endAt,
}) => {
  'id': id,
  'imageUrl': imageUrl,
  'title': title,
  'enabled': enabled,
  if (startAt != null) 'startAt': startAt,
  if (endAt != null) 'endAt': endAt,
};

void main() {
  group('HomeBanner model validation and schedule', () {
    test('valid legacy banner receives safe display defaults', () {
      final banner = HomeBanner.fromMap(_banner());
      expect(banner.id, 'banner-1');
      expect(banner.imageUrl, 'https://example.com/banner.webp');
      expect(banner.badge, 'DESAPAY');
      expect(banner.subtitle, isEmpty);
      expect(banner.enabled, isTrue);
      expect(banner.target, isNull);
    });

    test('scheduled banner is only available within its active window', () {
      final banner = HomeBanner.fromMap(_banner(
        startAt: '2026-01-01T00:00:00Z',
        endAt: '2026-12-31T23:59:59Z',
      ));
      expect(banner.isAvailableAt(DateTime.utc(2025, 12, 31, 23, 59)), isFalse);
      expect(banner.isAvailableAt(DateTime.utc(2026, 6, 1)), isTrue);
      expect(banner.isAvailableAt(DateTime.utc(2027, 1, 1)), isFalse);
    });

    test('disabled banners are never available', () {
      final banner = HomeBanner.fromMap(_banner(enabled: false));
      expect(banner.isAvailableAt(DateTime.utc(2026, 6, 1)), isFalse);
    });

    test('banner requires an HTTPS image and non-empty title', () {
      expect(
        () => HomeBanner.fromMap(_banner(imageUrl: 'http://example.com/banner.webp')),
        throwsFormatException,
      );
      expect(
        () => HomeBanner.fromMap(_banner(title: '  ')),
        throwsFormatException,
      );
    });
  });
}
