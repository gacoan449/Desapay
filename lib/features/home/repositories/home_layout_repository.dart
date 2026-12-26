import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/home_block.dart';

class HomeLayoutRepository {
  HomeLayoutRepository({
    FirebaseFirestore? firestore,
    SharedPreferences? preferences,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _preferences = preferences;

  final FirebaseFirestore _firestore;
  final SharedPreferences? _preferences;
  static const _cacheKey = 'desapay.home_layout.v1';

  HomeLayout _usableLayout(Map<String, dynamic> data) {
    final parsed = HomeLayout.fromMap(data);
    // Dokumen kosong/rusak tidak boleh mengosongkan beranda pengguna.
    return parsed.blocks.isEmpty ? HomeLayout.defaultLayout() : parsed;
  }

  Stream<HomeLayout> watchLayout() async* {
    var preferences = _preferences;
    var hasUsableLayout = false;
    try {
      preferences ??= await SharedPreferences.getInstance();
      final cached = preferences.getString(_cacheKey);
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached);
        if (decoded is Map<String, dynamic>) {
          final cachedLayout = _usableLayout(decoded);
          yield cachedLayout;
          hasUsableLayout = true;
        }
      }
    } catch (error) {
      debugPrint('Cache layout beranda tidak dapat dibaca: $error');
    }

    try {
      await for (final document in _firestore
          .collection('app_config')
          .doc('home_layout')
          .snapshots()) {
        final layout = document.exists
            ? _usableLayout(document.data() ?? const <String, dynamic>{})
            : HomeLayout.defaultLayout();
        yield layout;
        hasUsableLayout = true;
        try {
          preferences ??= await SharedPreferences.getInstance();
          await preferences.setString(_cacheKey, jsonEncode(layout.toMap()));
        } catch (error) {
          debugPrint('Cache layout beranda tidak dapat disimpan: $error');
        }
      }
    } catch (error) {
      debugPrint('Gagal memuat layout beranda; gunakan layout default: $error');
      if (!hasUsableLayout) {
        yield HomeLayout.defaultLayout();
      }
    }
  }

  Future<void> refresh() async {
    await _firestore.collection('app_config').doc('home_layout').get(
      const GetOptions(source: Source.server),
    );
  }
}
