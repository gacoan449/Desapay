import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Singleton service untuk Sonic Branding & Suara Notifikasi DesaPay.
///
/// - Preload 4 aset audio di `assets/sounds/` agar tanpa jeda.
/// - Aman di Web/PWA (error autoplay browser ditangkap diam-diam).
/// - Sonic branding selalu aktif; tidak ada preferensi mute di UI profil.
class DesaPaySoundService {
  DesaPaySoundService._();

  static final DesaPaySoundService instance = DesaPaySoundService._();

  static const String _clickAsset = 'sounds/desapay_click.mp3';
  static const String _successAsset = 'sounds/desapay_success.mp3';
  static const String _alertAsset = 'sounds/desapay_alert.mp3';
  static const String _notifBrandAsset = 'sounds/desapay_notif_brand.mp3';

  final Map<String, AudioPlayer> _players = {};
  bool _initialized = false;
  bool get isTrxEnabled => true;
  bool get isNotifEnabled => true;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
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
    await _play(_clickAsset);
  }

  Future<void> playSuccess() async {
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}
    await _play(_successAsset);
  }

  Future<void> playAlert() async {
    try {
      HapticFeedback.lightImpact();
    } catch (_) {}
    if (!force && !_trxEnabled) return;
    await _play(_alertAsset);
  }

  Future<void> playNotifBrand() async {
    try {
      HapticFeedback.lightImpact();
    } catch (_) {}
    await _play(_notifBrandAsset);
  }
}
