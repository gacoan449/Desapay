import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/home_banner.dart';

class HomeBannerRepository {
  HomeBannerRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<List<HomeBanner>> watchBanners({
    bool includeDefaults = true,
    String? target,
    String placement = 'home',
  }) {
    return _firestore.collection('banners').snapshots().map((snapshot) {
      final items = <HomeBanner>[];
      final requestedTarget = (target ?? '').trim().toLowerCase();
      final requestedPlacement = placement.trim().toLowerCase();
      for (final document in snapshot.docs) {
        try {
          final banner = HomeBanner.fromMap(document.data(), documentId: document.id);
          if (!banner.isAvailableAt(DateTime.now())) continue;
          final bannerPlacement = banner.placement.trim().toLowerCase();
          final isGlobalPlacement = bannerPlacement.isEmpty ||
              bannerPlacement == 'all' || bannerPlacement == 'general';
          final matchesPlacement = requestedPlacement.isEmpty ||
              isGlobalPlacement || bannerPlacement == requestedPlacement;
          if (!matchesPlacement) continue;

          final bannerTarget = (banner.target ?? '').trim().toLowerCase();
          final isGlobal = bannerTarget.isEmpty || bannerTarget == 'all';
          final matchesTarget = requestedTarget.isEmpty ||
              isGlobal ||
              bannerTarget == requestedTarget ||
              bannerTarget == 'ppob:*';
          if (matchesTarget) items.add(banner);
        } on FormatException catch (error) {
          debugPrint('Banner tidak valid diabaikan: $error');
        }
      }
      items.sort((a, b) => a.order.compareTo(b.order));
      if (items.isEmpty && includeDefaults && snapshot.docs.isEmpty) {
        return HomeBannerDefaults.build();
      }
      return items;
    }).handleError((Object error) {
      debugPrint('Gagal memuat banner: $error');
    });
  }
  Future<void> refresh() async {
    await _firestore.collection('banners').get(
      const GetOptions(source: Source.server),
    );
  }

}
