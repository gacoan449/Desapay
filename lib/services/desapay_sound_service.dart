import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Singleton service untuk Sonic Branding & Suara Notifikasi DesaPay.
///
/// - Preload 4 aset audio di `assets/sounds/` agar tanpa jeda.
/// - Aman di Web/PWA (error autoplay browser ditangkap diam-diam).
/// - Menghormati preferensi lokal `sound_trx_enabled` & `sound_notif_enabled`.
class DesaPaySoundService {
  DesaPaySoundService._();

  static final DesaPaySoundService instance = DesaPaySoundService._();

  static const String prefTrxEnabledKey = 'sound_trx_enabled';
  static const String prefNotifEnabledKey = 'sound_notif_enabled';

  static const String _clickAsset = 'sounds/desapay_click.mp3';
  static const String _successAsset = 'sounds/desapay_success.mp3';
  static const String _alertAsset = 'sounds/desapay_alert.mp3';
  static const String _notifBrandAsset = 'sounds/desapay_notif_brand.mp3';

  final Map<String, AudioPlayer> _players = {};
  bool _initialized = false;
  bool _trxEnabled = true;
  bool _notifEnabled = true;

  bool get isTrxEnabled => _trxEnabled;
  bool get isNotifEnabled => _notifEnabled;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _trxEnabled = prefs.getBool(prefTrxEnabledKey) ?? true;
      _notifEnabled = prefs.getBool(prefNotifEnabledKey) ?? true;
    } catch (e) {
      debugPrint('[DesaPaySoundService] prefs load skipped: ${e.runtimeType}');
    }
    for (final asset in const [
      _clickAsset,
      _successAsset,
      _alertAsset,
      _notifBrandAsset,
    ]) {
      _preload(asset);
    }
  }

  void _preload(String asset) {
    try {
      final player = AudioPlayer();
      player.setReleaseMode(ReleaseMode.stop);
      player.setSource(AssetSource(asset)).catchError((_) {});
      _players[asset] = player;
    } catch (_) {
      // Browser autoplay or headless platforms must never break app flow.
    }
  }

  Future<void> setTrxEnabled(bool value) async {
    _trxEnabled = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefTrxEnabledKey, value);
    } catch (_) {}
  }

  Future<void> setNotifEnabled(bool value) async {
    _notifEnabled = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefNotifEnabledKey, value);
    } catch (_) {}
  }

  Future<void> _play(String asset) async {
    if (!_initialized) {
      await init();
    }
    try {
      final player = _players.putIfAbsent(asset, () {
        final p = AudioPlayer();
        p.setReleaseMode(ReleaseMode.stop);
        return p;
      });
      await player.stop();
      await player.play(AssetSource(asset));
    } catch (e) {
      debugPrint('[DesaPaySoundService] play skipped ($asset): ${e.runtimeType}');
    }
  }

  Future<void> playClick() async {
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}
    if (!_trxEnabled) return;
    await _play(_clickAsset);
  }

  Future<void> playSuccess({bool force = false}) async {
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}
    if (!force && !_trxEnabled) return;
    await _play(_successAsset);
  }

  Future<void> playAlert({bool force = false}) async {
    try {
      HapticFeedback.lightImpact();
    } catch (_) {}
    if (!force && !_trxEnabled) return;
    await _play(_alertAsset);
  }

  Future<void> playNotifBrand({bool force = false}) async {
    try {
      HapticFeedback.lightImpact();
    } catch (_) {}
    if (!force && !_notifEnabled) return;
    await _play(_notifBrandAsset);
  }
}
