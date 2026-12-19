import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/home_block.dart';

class HomeLayoutRepository {
  HomeLayoutRepository({
    FirebaseFirestore? firestore,
    SharedPreferences? preferences,
    Future<Map<String, dynamic>?> Function()? loadLive,
    Future<String?> Function()? loadCache,
    Stream<Map<String, dynamic>?> Function()? firestoreLayouts,
    Future<void> Function(Map<String, dynamic>)? saveCache,
  })  : _firestore = firestore,
        _preferences = preferences,
        _loadLiveOverride = loadLive,
        _loadCacheOverride = loadCache,
        _firestoreLayoutsOverride = firestoreLayouts,
        _saveCacheOverride = saveCache;

  final FirebaseFirestore? _firestore;
  final SharedPreferences? _preferences;
  final Future<Map<String, dynamic>?> Function()? _loadLiveOverride;
  final Future<String?> Function()? _loadCacheOverride;
  final Stream<Map<String, dynamic>?> Function()? _firestoreLayoutsOverride;
  final Future<void> Function(Map<String, dynamic>)? _saveCacheOverride;
  static const _cacheKey = 'desapay.home_layout.v1';

  HomeLayout? _tryUsableLayout(Map<String, dynamic> data) {
    try {
      final parsed = HomeLayout.fromMap(data);
      return parsed.blocks.isEmpty ? null : parsed;
    } catch (error) {
      debugPrint('Layout beranda tidak valid: $error');
      return null;
    }
  }

  Future<Map<String, dynamic>?> _loadLive() async {
    if (_loadLiveOverride != null) return _loadLiveOverride!();
    try {
      final row = await Supabase.instance.client
          .from('page_layout_live')
          .select('config,version')
          .eq('page_key', 'home')
          .maybeSingle();
      final config = row?['config'];
      return config is Map ? Map<String, dynamic>.from(config) : null;
    } catch (error) {
      debugPrint('Layout live Supabase tidak tersedia: $error');
      return null;
    }
  }

  Future<String?> _loadCache() async {
    if (_loadCacheOverride != null) return _loadCacheOverride!();
    try {
      final prefs = _preferences ?? await SharedPreferences.getInstance();
      return prefs.getString(_cacheKey);
    } catch (error) {
      debugPrint('Cache layout beranda tidak tersedia: $error');
      return null;
    }
  }

  Future<void> _saveCache(Map<String, dynamic> data) async {
    if (_saveCacheOverride != null) {
      await _saveCacheOverride!(data);
      return;
    }
    try {
      final prefs = _preferences ?? await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(data));
    } catch (error) {
      debugPrint('Cache layout beranda tidak dapat disimpan: $error');
    }
  }

  Stream<Map<String, dynamic>?> _firestoreLayouts() {
    if (_firestoreLayoutsOverride != null) return _firestoreLayoutsOverride!();
    return (_firestore ?? FirebaseFirestore.instance).collection('app_config').doc('home_layout').snapshots()
        .map((snapshot) => snapshot.exists ? snapshot.data() : null);
  }

  Stream<HomeLayout> watchLayout() async* {
    var emittedUsable = false;
    try {
      final live = await _loadLive();
      if (live != null) {
        final layout = _tryUsableLayout(live);
        if (layout != null) {
          yield layout;
          emittedUsable = true;
          await _saveCache(layout.toMap());
          return;
        }
      }
    } catch (error) {
      debugPrint('Layout live rusak; lanjut ke cache: $error');
    }

    if (!emittedUsable) {
      try {
        final cached = await _loadCache();
        if (cached != null && cached.isNotEmpty) {
          final decoded = jsonDecode(cached);
          if (decoded is Map) {
            final layout = _tryUsableLayout(Map<String, dynamic>.from(decoded));
            if (layout != null) {
              yield layout;
              emittedUsable = true;
              return;
            }
          }
        }
      } catch (error) {
        debugPrint('Cache layout beranda rusak; lanjut ke Firestore: $error');
      }
    }

    try {
      await for (final data in _firestoreLayouts()) {
        final usable = data == null ? null : _tryUsableLayout(data);
        final layout = usable ?? HomeLayout.defaultLayout();
        yield layout;
        emittedUsable = true;
        if (usable != null) await _saveCache(layout.toMap());
      }
    } catch (error) {
      debugPrint('Firestore layout fallback gagal: $error');
      if (!emittedUsable) yield HomeLayout.defaultLayout();
    }
  }

  Future<void> refresh() async {
    await _loadLive();
    await (_firestore ?? FirebaseFirestore.instance).collection('app_config').doc('home_layout').get(
      const GetOptions(source: Source.server),
    );
  }
}
