import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_tokens.dart';
import 'tema.dart';
import 'warna.dart';
import 'theme_palette.dart';

/// Memuat tema global dari app_config/theme, dengan cache lokal dan fallback aman.
/// Dokumen hanya dibaca; perubahan konfigurasi tetap dilakukan melalui jalur admin.
class ThemeController extends ChangeNotifier {
  ThemeController({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    SharedPreferences? preferences,
  })  : _firestore = firestore,
        _auth = auth,
        _preferences = preferences;

  static const _cacheKey = 'desapay.theme.v1';
  static const _modeKey = 'desapay.theme.mode.v1';
  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _auth;
  SharedPreferences? _preferences;

  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _notify();
    try {
      _preferences ??= await SharedPreferences.getInstance();
      final savedMode = switch (mode) {
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
        ThemeMode.light => 'light',
      };
      await _preferences!.setString(_modeKey, savedMode);
    } catch (error) {
      debugPrint('Gagal menyimpan mode tema: $error');
    }
  }

  Future<void> toggleThemeMode() => setThemeMode(
        _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
      );

  Color _primary = WarnaDesaPay.primary;
  Color _secondary = WarnaDesaPay.secondary;
  Color _success = WarnaDesaPay.success;
  Color _warning = WarnaDesaPay.warning;
  Color _danger = WarnaDesaPay.danger;
  bool _started = false;
  bool _disposed = false;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _themeSubscription;
  int _authGeneration = 0;

  @visibleForTesting
  static ThemeController withConfiguredTokensForTest(Map<String, dynamic> configured) {
    final controller = ThemeController();
    Color configuredAccent(String key, Color fallback) {
      final candidate = ThemePalette.parseColor(configured[key]);
      if (candidate == null) return fallback;
      final foreground = candidate.computeLuminance();
      final background = AppTokens.dark.background.computeLuminance();
      final lighter = foreground > background ? foreground : background;
      final darker = foreground > background ? background : foreground;
      return (lighter + 0.05) / (darker + 0.05) >= 3 ? candidate : fallback;
    }

    controller
      .._primary = configuredAccent('primary', AppTokens.dark.primary)
      .._secondary = configuredAccent('secondary', AppTokens.dark.secondary)
      .._success = configuredAccent('success', AppTokens.dark.success)
      .._warning = configuredAccent('warning', AppTokens.dark.warning)
      .._danger = configuredAccent('danger', AppTokens.dark.danger);
    return controller;
  }

  ThemeData get lightTheme => TemaDesaPay.buildTheme(
    brightness: Brightness.light,
    tokens: AppTokens.light.copyWith(
      primary: _primary,
      secondary: _secondary,
      success: _success,
      warning: _warning,
      danger: _danger,
    ),
  );

  ThemeData get darkTheme => TemaDesaPay.buildTheme(
    brightness: Brightness.dark,
    tokens: AppTokens.dark.copyWith(
      primary: _primary,
      secondary: _secondary,
      success: _success,
      warning: _warning,
      danger: _danger,
    ),
  );

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      _preferences ??= await SharedPreferences.getInstance();
      final savedMode = _preferences!.getString(_modeKey);
      final restoredMode = switch (savedMode) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };
      if (_themeMode != restoredMode) {
        _themeMode = restoredMode;
        _notify();
      }
      final cached = _preferences!.getString(_cacheKey);
      if (cached != null) _applyJson(cached, notify: true);
    } catch (error) {
      debugPrint('Theme cache tidak tersedia; memakai tema bawaan: $error');
    }
    if (_disposed) return;
    _authSubscription = (_auth ?? FirebaseAuth.instance).authStateChanges().listen((user) {
      final generation = ++_authGeneration;
      final previousSubscription = _themeSubscription;
      _themeSubscription = null;
      if (previousSubscription != null) {
        unawaited(previousSubscription.cancel());
      }
      if (user == null || _disposed) return;
      _themeSubscription = (_firestore ?? FirebaseFirestore.instance)
          .collection('app_config')
          .doc('theme')
          .snapshots()
          .listen((snapshot) {
        // Abaikan event tertunda dari akun sebelumnya setelah auth berganti.
        if (!_disposed && generation == _authGeneration) {
          _onThemeSnapshot(snapshot);
        }
      }, onError: (Object error) {
        // Pertahankan cache/default jika dokumen belum tersedia atau akses ditolak.
        if (!_disposed && generation == _authGeneration) {
          debugPrint('Tema live tidak dapat dibaca; memakai cache/default: $error');
        }
      });
    });
  }

  void _onThemeSnapshot(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    if (!snapshot.exists) {
      _primary = WarnaDesaPay.primary;
      _secondary = WarnaDesaPay.secondary;
      _notify();
      unawaited(_clearCache());
      return;
    }
    final data = snapshot.data();
    if (data == null) return;
    final live = data['live'] is Map<String, dynamic>
        ? data['live'] as Map<String, dynamic>
        : data;
    final tokens = live['tokens'] is Map<String, dynamic>
        ? live['tokens'] as Map<String, dynamic>
        : live;
    if (data['enabled'] == false ||
        live['enabled'] == false ||
        tokens['enabled'] == false) {
      _primary = WarnaDesaPay.primary;
      _secondary = WarnaDesaPay.secondary;
      _notify();
      unawaited(_clearCache());
      return;
    }
    final primary = ThemePalette.parseColor(tokens['primary']);
    final secondary = ThemePalette.parseColor(tokens['secondary']);
    if (primary == null && secondary == null) return;
    if (primary != null) _primary = primary;
    if (secondary != null) _secondary = secondary;
    _notify();
    unawaited(_saveCache());
  }

  void _applyJson(String raw, {required bool notify}) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return;
    final primary = ThemePalette.parseColor(decoded['primary']);
    final secondary = ThemePalette.parseColor(decoded['secondary']);
    if (primary != null) _primary = primary;
    if (secondary != null) _secondary = secondary;
    if (notify) _notify();
  }

  Future<void> _clearCache() async {
    try {
      await _preferences?.remove(_cacheKey);
    } catch (error) {
      debugPrint('Gagal menghapus cache tema: $error');
    }
  }

  Future<void> _saveCache() async {
    try {
      _preferences ??= await SharedPreferences.getInstance();
      await _preferences!.setString(_cacheKey, jsonEncode({
        'primary': '#${_primary.value.toRadixString(16).padLeft(8, '0')}',
        'secondary': '#${_secondary.value.toRadixString(16).padLeft(8, '0')}',
      }));
    } catch (error) {
      debugPrint('Gagal menyimpan cache tema: $error');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authGeneration++;
    if (_authSubscription != null) unawaited(_authSubscription!.cancel());
    if (_themeSubscription != null) unawaited(_themeSubscription!.cancel());
    super.dispose();
  }
}
