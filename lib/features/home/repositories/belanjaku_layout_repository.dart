import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class BelanjakuLayoutRepository {
  BelanjakuLayoutRepository({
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
  static const _cacheKey = 'desapay.belanjaku_layout.v1';
  static const _sections = {'banner', 'categories', 'vouchers', 'products'};

  static Map<String, dynamic> defaults() => {
    'bannerTitle': 'Belanja mudah langsung di aplikasi',
    'bannerSubtitle': 'Sayur segar, frozen food, sembako, dan kebutuhan rumah tangga lainnya.',
    'primaryColor': '#0756D8',
    'accentColor': '#0798EA',
    'sections': ['banner', 'categories', 'vouchers', 'products'],
    'enabledSections': ['banner', 'categories', 'vouchers', 'products'],
  };

  Map<String, dynamic>? _validate(Map<String, dynamic>? raw) {
    if (raw == null) return null;
    try {
      final sections = raw['sections'];
      final enabled = raw['enabledSections'];
      final primary = raw['primaryColor'] ?? '#0756D8';
      final accent = raw['accentColor'] ?? '#0798EA';
      if (sections is! List || sections.isEmpty || sections.length > 4 ||
          enabled is! List ||
          sections.any((v) => v is! String || !_sections.contains(v)) ||
          enabled.any((v) => v is! String || !_sections.contains(v)) ||
          primary is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(primary) ||
          accent is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(accent)) {
        return null;
      }
      return {
        ...defaults(),
        ...raw,
        'sections': sections.cast<String>(),
        'enabledSections': enabled.cast<String>(),
      };
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _loadLive() async {
    if (_loadLiveOverride != null) return _validate(await _loadLiveOverride!());
    try {
      final row = await Supabase.instance.client.from('page_layout_live')
          .select('config').eq('page_key', 'belanjaku').maybeSingle();
      final config = row?['config'];
      return _validate(config is Map ? Map<String, dynamic>.from(config) : null);
    } catch (error) {
      debugPrint('Layout Belanjaku live Supabase tidak tersedia: $error');
      return null;
    }
  }

  Future<String?> _loadCache() async {
    if (_loadCacheOverride != null) return _loadCacheOverride!();
    try {
      final prefs = _preferences ?? await SharedPreferences.getInstance();
      return prefs.getString(_cacheKey);
    } catch (error) {
      debugPrint('Cache Belanjaku tidak tersedia: $error');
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
      debugPrint('Cache Belanjaku gagal disimpan: $error');
    }
  }

  Stream<Map<String, dynamic>?> _firestoreLayouts() {
    if (_firestoreLayoutsOverride != null) return _firestoreLayoutsOverride!();
    return (_firestore ?? FirebaseFirestore.instance)
        .collection('settings').doc('belanjaku').snapshots()
        .map((snapshot) {
          final data = snapshot.data();
          final raw = data?['homeLayout'];
          return raw is Map ? Map<String, dynamic>.from(raw) : null;
        });
  }

  Stream<Map<String, dynamic>> watchLayout() async* {
    try {
      final live = await _loadLive();
      if (live != null) {
        yield live;
        await _saveCache(live);
        return;
      }
    } catch (error) {
      debugPrint('Layout Belanjaku live rusak: $error');
    }
    try {
      final cached = await _loadCache();
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached);
        final layout = _validate(decoded is Map ? Map<String, dynamic>.from(decoded) : null);
        if (layout != null) {
          yield layout;
          return;
        }
      }
    } catch (error) {
      debugPrint('Cache Belanjaku rusak: $error');
    }
    try {
      await for (final raw in _firestoreLayouts()) {
        final layout = _validate(raw);
        yield layout ?? defaults();
        if (layout != null) await _saveCache(layout);
      }
    } catch (error) {
      debugPrint('Firestore layout Belanjaku gagal; gunakan default: $error');
      yield defaults();
    }
  }
}
