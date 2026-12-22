import 'package:cloud_firestore/cloud_firestore.dart';

class HomeBanner {
  const HomeBanner({
    required this.id, required this.imageUrl, required this.badge,
    required this.title, required this.subtitle, required this.order,
    this.target, this.placement = 'all', this.enabled = true, this.startAt, this.endAt,
  });

  final String id, imageUrl, badge, title, subtitle;
  final int order;
  final String? target;
  final String placement;
  final bool enabled;
  final DateTime? startAt;
  final DateTime? endAt;

  bool isAvailableAt(DateTime now) =>
      enabled && (startAt == null || !now.isBefore(startAt!)) &&
      (endAt == null || !now.isAfter(endAt!));

  factory HomeBanner.fromMap(Map<String, dynamic> data, {String? documentId}) {
    final id = (data['id'] is String ? data['id'] as String : documentId)?.trim();
    final image = data['imageUrl'];
    final title = data['title'];
    final placement = data['placement'] is String
        ? (data['placement'] as String).trim().toLowerCase()
        : 'all';
    final imageUri = image is String && image.trim().isNotEmpty
        ? Uri.tryParse(image.trim())
        : null;
    final validImage = imageUri != null && imageUri.scheme == 'https' && imageUri.host.isNotEmpty;
    if (id == null || id.isEmpty || (placement != 'chat_ai' && !validImage) ||
        (imageUri != null && !validImage) || title is! String || title.trim().isEmpty) {
      throw const FormatException('Banner memerlukan id, imageUrl, dan title.');
    }
    return HomeBanner(
      id: id, imageUrl: image is String ? image.trim() : '',
      badge: data['badge'] is String ? data['badge'] as String : 'DESAPAY',
      title: title.trim(),
      subtitle: data['subtitle'] is String ? data['subtitle'] as String : '',
      order: data['order'] is num ? (data['order'] as num).toInt() : 0,
      target: data['target'] is String ? data['target'] as String : null,
      placement: placement,
      enabled: data['enabled'] is bool ? data['enabled'] as bool : true,
      startAt: _parseSchedule(data['startAt']),
      endAt: _parseSchedule(data['endAt']),
    );
  }
  static DateTime? _parseSchedule(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}

class HomeBannerDefaults {
  static List<HomeBanner> build() => const [
    HomeBanner(
      id: 'default-1',
      imageUrl: 'https://images.unsplash.com/photo-1556742049-0cfed4f6a45d?w=1200&q=85',
      badge: 'DESAPAY',
      title: 'Semua kebutuhan digital',
      subtitle: 'Praktis, cepat, dan langsung dari aplikasi.',
      order: 0,
    ),
    HomeBanner(
      id: 'default-2',
      imageUrl: 'https://images.unsplash.com/photo-1556740749-887f6717d7e4?w=1200&q=85',
      badge: 'TRANSAKSI CEPAT',
      title: 'Pulsa & paket data',
      subtitle: 'Pilih layanan favoritmu tanpa ribet.',
      order: 1,
    ),
    HomeBanner(
      id: 'default-3',
      imageUrl: 'https://images.unsplash.com/photo-1556740738-b6a63e27c4df?w=1200&q=85',
      badge: 'HEMAT',
      title: 'Bayar tagihan lebih mudah',
      subtitle: 'PLN, internet, BPJS, PDAM dan lainnya.',
      order: 2,
    ),
  ];
}
