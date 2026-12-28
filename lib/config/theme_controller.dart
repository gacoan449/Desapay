import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_tokens.dart';
import 'tema.dart';
import 'theme_palette.dart';

/// Memuat tema global dari app_config/theme, dengan cache lokal dan fallback aman.
/// Dokumen hanya dibaca; perubahan konfigurasi tetap dilakukan melalui jalur admin.
class ThemeController extends ChangeNotifier {
  static ThemeController? instance;

  ThemeController({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    SharedPreferences? preferences,
  })  : _firestore = firestore,
        _auth = auth,
        _preferences = preferences {
    instance = this;
  }

  @visibleForTesting
  ThemeController.withConfiguredTokensForTest(Map<String, dynamic> tokens)
      : _firestore = null,
        _auth = null {
    _applyTokens(tokens);
  }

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
      await _preferences!.setString(_modeKey, mode == ThemeMode.dark ? 'dark' : 'light');
    } catch (error) {
      debugPrint('Gagal menyimpan mode tema: $error');
    }
  }

  Future<void> toggleThemeMode() =>
      setThemeMode(_themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);

  Color _primary = AppTokens.light.primary;
  Color _secondary = AppTokens.light.secondary;
  Color _background = AppTokens.light.background;
  Color _surface = AppTokens.light.surface;
  Color _textMain = AppTokens.light.textMain;
  Color _success = AppTokens.light.success;
  Color _warning = AppTokens.light.warning;
  Color _danger = AppTokens.light.danger;
  double _radiusCard = AppTokens.light.radiusCard;
  bool _started = false;
  bool _disposed = false;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _themeSubscription;
  int _authGeneration = 0;

  ThemeData get lightTheme => TemaDesaPay.buildTheme(
    brightness: Brightness.light,
    tokens: AppTokens.light.copyWith(primary: _primary, secondary: _secondary, background: _background, surface: _surface, textMain: _textMain, success: _success, warning: _warning, danger: _danger, radiusCard: _radiusCard),
  );

  static bool _hasDarkUiContrast(Color foreground, Color background) {
    final a = foreground.computeLuminance();
    final b = background.computeLuminance();
    final lighter = a > b ? a : b;
    final darker = a > b ? b : a;
    return (lighter + 0.05) / (darker + 0.05) >= 3.0;
  }

  Color _darkAccent(Color configured, Color fallback) =>
      _hasDarkUiContrast(configured, AppTokens.dark.background)
          ? configured
          : fallback;

  ThemeData get darkTheme => TemaDesaPay.buildTheme(
    brightness: Brightness.dark,
    tokens: AppTokens.dark.copyWith(
      primary: _darkAccent(_primary, AppTokens.dark.primary),
      secondary: _darkAccent(_secondary, AppTokens.dark.secondary),
      success: _darkAccent(_success, AppTokens.dark.success),
      warning: _darkAccent(_warning, AppTokens.dark.warning),
      danger: _darkAccent(_danger, AppTokens.dark.danger),
    ),
  );

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      _preferences ??= await SharedPreferences.getInstance();
      final savedMode = _preferences!.getString(_modeKey);
      if (savedMode == 'dark') {
        _themeMode = ThemeMode.dark;
        _notify();
      } else if (savedMode == 'light') {
        _themeMode = ThemeMode.light;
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

  void _applyTokens(Map<String, dynamic> tokens) {
    _primary = ThemePalette.parseColor(tokens['primary']) ?? AppTokens.light.primary;
    _secondary = ThemePalette.parseColor(tokens['secondary']) ?? AppTokens.light.secondary;
    _background = ThemePalette.parseColor(tokens['background']) ?? AppTokens.light.background;
    _surface = ThemePalette.parseColor(tokens['surface']) ?? AppTokens.light.surface;
    _textMain = ThemePalette.parseColor(tokens['textMain']) ?? AppTokens.light.textMain;
    _success = ThemePalette.parseColor(tokens['success']) ?? AppTokens.light.success;
    _warning = ThemePalette.parseColor(tokens['warning']) ?? AppTokens.light.warning;
    _danger = ThemePalette.parseColor(tokens['danger']) ?? AppTokens.light.danger;
    final radius = tokens['radiusCard'];
    _radiusCard = radius is num && radius >= 0 && radius <= 48
        ? radius.toDouble()
        : AppTokens.light.radiusCard;
  }

  void _resetTokens() {
    _primary = AppTokens.light.primary;
    _secondary = AppTokens.light.secondary;
    _background = AppTokens.light.background;
    _surface = AppTokens.light.surface;
    _textMain = AppTokens.light.textMain;
    _success = AppTokens.light.success;
    _warning = AppTokens.light.warning;
    _danger = AppTokens.light.danger;
    _radiusCard = AppTokens.light.radiusCard;
  }

  void _onThemeSnapshot(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    if (!snapshot.exists) {
      _resetTokens();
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
      _resetTokens();
      _notify();
      unawaited(_clearCache());
      return;
    }
    _applyTokens(tokens);
    _notify();
    unawaited(_saveCache());
  }

  void _applyJson(String raw, {required bool notify}) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return;
    _applyTokens(decoded);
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
        'background': '#${_background.value.toRadixString(16).padLeft(8, '0')}',
        'surface': '#${_surface.value.toRadixString(16).padLeft(8, '0')}',
        'textMain': '#${_textMain.value.toRadixString(16).padLeft(8, '0')}',
        'success': '#${_success.value.toRadixString(16).padLeft(8, '0')}',
        'warning': '#${_warning.value.toRadixString(16).padLeft(8, '0')}',
        'danger': '#${_danger.value.toRadixString(16).padLeft(8, '0')}',
        'radiusCard': _radiusCard,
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
