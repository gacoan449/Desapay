import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/home_block.dart';

class HomeLayoutRepository {
  HomeLayoutRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<HomeLayout> watchLayout() {
    return _firestore.collection('app_config').doc('home_layout').snapshots().map((doc) {
      if (!doc.exists) return HomeLayout.defaultLayout();
      try {
        return HomeLayout.fromMap(doc.data() ?? const <String, dynamic>{});
      } on FormatException catch (error) {
        debugPrint('Layout beranda tidak valid; gunakan default: $error');
        return HomeLayout.defaultLayout();
      }
    }).handleError((Object error) {
      debugPrint('Gagal memuat layout beranda: $error');
      return HomeLayout.defaultLayout();
    });
  }
}
