import 'package:cloud_firestore/cloud_firestore.dart';

/// Satu blok yang dapat disusun di beranda DesaPay.
class HomeBlock {
  const HomeBlock({
    required this.id,
    required this.type,
    required this.enabled,
    required this.order,
    required this.config,
    this.audience,
    this.startAt,
    this.endAt,
  });

  final String id;
  final String type;
  final bool enabled;
  final int order;
  final Map<String, dynamic> config;

  /// String segment atau map aturan audience dari dokumen Firestore.
  final Object? audience;
  final DateTime? startAt;
  final DateTime? endAt;

  factory HomeBlock.fromMap(
    Map<String, dynamic> data, {
    String? documentId,
  }) {
    final rawId = data['id'];
    final id = rawId is String && rawId.trim().isNotEmpty
        ? rawId.trim()
        : documentId?.trim();

    final rawType = data['type'];
    if (id == null || id.isEmpty) {
      throw const FormatException('HomeBlock membutuhkan id.');
    }
    if (rawType is! String || rawType.trim().isEmpty) {
      throw FormatException('HomeBlock "$id" membutuhkan type.');
    }

    final rawOrder = data['order'];
    final rawConfig = data['config'];

    return HomeBlock(
      id: id,
      type: rawType.trim(),
      enabled: data['enabled'] is bool ? data['enabled'] as bool : true,
      order: rawOrder is num ? rawOrder.toInt() : 0,
      config: _stringKeyedMap(rawConfig) ?? const <String, dynamic>{},
      audience: data['audience'],
      startAt: _parseDate(data['startAt']),
      endAt: _parseDate(data['endAt']),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type,
        'enabled': enabled,
        'order': order,
        'config': config,
        if (audience != null) 'audience': audience,
        if (startAt != null) 'startAt': startAt!.toIso8601String(),
        if (endAt != null) 'endAt': endAt!.toIso8601String(),
      };

  /// Memastikan blok aktif dan berada dalam rentang jadwal tayang.
  bool isAvailableAt(DateTime now) {
    if (!enabled) return false;
    if (startAt != null && now.isBefore(startAt!)) return false;
    if (endAt != null && !now.isBefore(endAt!)) return false;
    return true;
  }

  /// Audience yang tidak dikenal tidak ditampilkan secara default.
  bool matchesAudience({
    required bool isNewUser,
    required bool isKycPending,
    required String memberLevel,
  }) {
    final rawAudience = audience;
    if (rawAudience == null) return true;

    final Map<String, dynamic>? rule;
    if (rawAudience is String) {
      rule = <String, dynamic>{'segment': rawAudience};
    } else {
      rule = _stringKeyedMap(rawAudience);
    }
    if (rule == null) return false;

    final segment = (rule['segment'] ?? rule['type'] ?? 'all')
        .toString()
        .trim()
        .toLowerCase();

    switch (segment) {
      case '':
      case 'all':
      case 'everyone':
        return true;
      case 'new_user':
        return isNewUser;
      case 'kyc_pending':
        return isKycPending;
      case 'member_level':
        final rawLevels = rule['levels'] ?? rule['level'] ?? rule['value'];
        final levels = rawLevels is Iterable
            ? rawLevels.map((value) => value.toString().toLowerCase()).toSet()
            : rawLevels is String
                ? <String>{rawLevels.toLowerCase()}
                : <String>{};
        return levels.contains(memberLevel.trim().toLowerCase());
      default:
        return false;
    }
  }

  static Map<String, dynamic>? _stringKeyedMap(Object? value) {
    if (value is! Map) return null;
    final result = <String, dynamic>{};
    for (final entry in value.entries) {
      if (entry.key is String) {
        result[entry.key as String] = entry.value;
      }
    }
    return result;
  }

  static DateTime? _parseDate(Object? value) {
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}

/// Snapshot layout beranda; mendukung bentuk live.blocks maupun live langsung
/// berupa daftar blok agar migrasi dokumen dapat dilakukan bertahap.
class HomeLayout {
  HomeLayout({
    required this.version,
    required List<HomeBlock> blocks,
  }) : blocks = List<HomeBlock>.unmodifiable(
          <HomeBlock>[...blocks]..sort(_compareBlocks),
        );

  final int version;
  final List<HomeBlock> blocks;

  factory HomeLayout.defaultLayout() => HomeLayout(
        version: 1,
        blocks: const [
          HomeBlock(id: 'saldo', type: 'saldo_card', enabled: true, order: 10, config: {}),
          HomeBlock(id: 'banner', type: 'banner_carousel', enabled: true, order: 20, config: {}),
          HomeBlock(id: 'quick-actions', type: 'quick_actions', enabled: true, order: 30, config: {}),
          HomeBlock(id: 'menu', type: 'menu_grid', enabled: true, order: 40, config: {}),
          HomeBlock(id: 'announcement', type: 'announcement', enabled: true, order: 50, config: {}),
          HomeBlock(id: 'promo', type: 'promo_cards', enabled: true, order: 60, config: {}),
          HomeBlock(id: 'highlights', type: 'service_highlights', enabled: true, order: 70, config: {}),
          HomeBlock(id: 'member', type: 'member_badge', enabled: true, order: 80, config: {}),
          HomeBlock(id: 'cs', type: 'cs_button', enabled: true, order: 90, config: {}),
          HomeBlock(id: 'promo-strip', type: 'promo_strip', enabled: true, order: 100, config: {}),
          HomeBlock(id: 'flash-promo', type: 'flash_promo', enabled: true, order: 110, config: {}),
          HomeBlock(id: 'voucher-strip', type: 'voucher_strip', enabled: true, order: 120, config: {}),
        ],
      );

  Map<String, dynamic> toMap() => {
        'version': version,
        'live': {'blocks': blocks.map((block) => block.toMap()).toList()},
      };

  static const Set<String> supportedBlockTypes = {
    'saldo_card', 'banner_carousel', 'quick_actions', 'menu_grid',
    'announcement', 'promo_cards', 'service_highlights', 'member_badge',
    'cs_button', 'promo_strip', 'flash_promo', 'voucher_strip', 'footer_cs',
  };

  factory HomeLayout.fromMap(Map<String, dynamic> data) {
    final rawLive = data['live'];
    final Map<String, dynamic>? liveMap =
        HomeBlock._stringKeyedMap(rawLive);
    final rawBlocks = liveMap?['blocks'] ??
        (rawLive is List ? rawLive : data['blocks']);

    final blocks = <HomeBlock>[];
    if (rawBlocks is List) {
      for (var index = 0; index < rawBlocks.length; index++) {
        final rawBlock = rawBlocks[index];
        if (rawBlock is! Map) continue;
        final blockMap = HomeBlock._stringKeyedMap(rawBlock);
        if (blockMap == null) continue;
        try {
          final parsed = HomeBlock.fromMap(
            blockMap,
            documentId: 'home-block-$index',
          );
          if (!supportedBlockTypes.contains(parsed.type)) continue;
          blocks.add(parsed);
        } on FormatException {
          // Abaikan entri konfigurasi rusak; blok lain tetap dapat tampil.
        }
      }
    }

    final rawVersion = data['version'];
    return HomeLayout(
      version: rawVersion is num ? rawVersion.toInt() : 1,
      blocks: blocks,
    );
  }

  static int _compareBlocks(HomeBlock a, HomeBlock b) {
    final byOrder = a.order.compareTo(b.order);
    return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
  }
}
