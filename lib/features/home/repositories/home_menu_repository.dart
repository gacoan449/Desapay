import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/home_menu.dart';

class HomeMenuRepository {
  HomeMenuRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<List<HomeMenu>> watchMenus() {
    return _firestore.collection('home_menus').snapshots().map((snapshot) {
      final menus = <HomeMenu>[];
      for (final document in snapshot.docs) {
        try {
          final menu = HomeMenu.fromMap(document.data(), documentId: document.id);
          if (menu.enabled && menu.isAvailableAt(DateTime.now())) menus.add(menu);
        } on FormatException catch (error) {
          debugPrint('Konfigurasi home_menus diabaikan: $error');
        }
      }
      menus.sort((a, b) {
        final order = a.order.compareTo(b.order);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
      return snapshot.docs.isEmpty ? HomeMenuDefaults.build() : menus;
    }).handleError((Object error, StackTrace stackTrace) {
      debugPrint('Gagal memuat home_menus; gunakan daftar default: $error');
      Error.throwWithStackTrace(error, stackTrace);
    });
  }
  Future<void> refresh() async {
    await _firestore.collection('home_menus').get(
      const GetOptions(source: Source.server),
    );
  }

}
