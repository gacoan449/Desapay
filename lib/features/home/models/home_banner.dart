class HomeBanner {
  const HomeBanner({
    required this.id, required this.imageUrl, required this.badge,
    required this.title, required this.subtitle, required this.order,
    this.target, this.enabled = true,
  });

  final String id, imageUrl, badge, title, subtitle;
  final int order;
  final String? target;
  final bool enabled;

  factory HomeBanner.fromMap(Map<String, dynamic> data, {String? documentId}) {
    final id = (data['id'] is String ? data['id'] as String : documentId)?.trim();
    final image = data['imageUrl'];
    final title = data['title'];
    final imageUri = image is String ? Uri.tryParse(image.trim()) : null;
    if (id == null || id.isEmpty || imageUri == null || imageUri.scheme != 'https' || imageUri.host.isEmpty ||
        title is! String || title.trim().isEmpty) {
      throw const FormatException('Banner memerlukan id, imageUrl, dan title.');
    }
    return HomeBanner(
      id: id, imageUrl: image.trim(),
      badge: data['badge'] is String ? data['badge'] as String : 'DESAPAY',
      title: title.trim(),
      subtitle: data['subtitle'] is String ? data['subtitle'] as String : '',
      order: data['order'] is num ? (data['order'] as num).toInt() : 0,
      target: data['target'] is String ? data['target'] as String : null,
      enabled: data['enabled'] is bool ? data['enabled'] as bool : true,
    );
  }
}
