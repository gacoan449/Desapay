import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/home_banner.dart';

class HomeBannerRepository {
  HomeBannerRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<List<HomeBanner>> watchBanners() {
    return _firestore.collection('banners').snapshots().map((snapshot) {
      final items = <HomeBanner>[];
      for (final document in snapshot.docs) {
        try {
          final banner = HomeBanner.fromMap(document.data(), documentId: document.id);
          if (banner.isAvailableAt(DateTime.now())) items.add(banner);
        } on FormatException catch (error) {
          debugPrint('Banner tidak valid diabaikan: $error');
        }
      }
      items.sort((a, b) => a.order.compareTo(b.order));
      return snapshot.docs.isEmpty ? HomeBannerDefaults.build() : items;
    }).handleError((Object error, StackTrace stackTrace) {
      debugPrint('Gagal memuat banner: $error');
      Error.throwWithStackTrace(error, stackTrace);
    });
  }
  Future<void> refresh() async {
    await _firestore.collection('banners').get(
      const GetOptions(source: Source.server),
    );
  }

}
