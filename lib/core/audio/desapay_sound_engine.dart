import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// Procedural audio engine generating glossy, multi-harmonic PCM WAV effects
/// in memory. No MP3/WAV assets need to be bundled with the application.
class DesaPaySoundEngine {
  DesaPaySoundEngine._();
  static final DesaPaySoundEngine instance = DesaPaySoundEngine._();

  final AudioPlayer _player = AudioPlayer();
  bool _muted = false;
  bool get muted => _muted;

  Future<void> setMuted(bool value) async {
    _muted = value;
    if (value) await _player.stop();
  }

  /// Crisp glossy UI tap feedback.
  Future<void> playTap() => _chime(
        frequencies: [660],
        durations: [35],
        volume: 0.22,
        harmonic: 0.18,
      );

  /// Bright Shopee/GoPay-style coin chime with subtle shimmer overtone.
  Future<void> playCoin() => _chime(
        frequencies: [1046.50, 1318.51, 1567.98],
        durations: [55, 65, 160],
        volume: 0.38,
        harmonic: 0.30,
      );

  /// Satisfying cash register ding for completed DesaMart orders.
  Future<void> playCashRegister() => _chime(
        frequencies: [1046.50, 1318.51, 1567.98, 2093.00],
        durations: [55, 60, 70, 180],
        volume: 0.38,
        harmonic: 0.32,
      );

  /// Ascending pitch chime scaled by [combo] count.
  Future<void> playCombo(int combo) {
    final boost = math.min(combo, 6) * 55.0;
    return _chime(
      frequencies: [659.25 + boost, 880.0 + boost, 1174.66 + boost],
      durations: [50, 55, 110],
      volume: 0.34,
      harmonic: 0.28,
    );
  }

  /// Soft water splash noise + low tone when casting bait.
  Future<void> playSplash() => _noiseTone(240, 0.20, 0.16);

  /// Urgent double ping when a fish bites the hook.
  Future<void> playBiteAlert() => _chime(
        frequencies: [880.0, 1318.51, 880.0, 1567.98],
        durations: [55, 65, 55, 120],
        volume: 0.40,
        harmonic: 0.25,
      );

  /// Light tactile click for reeling line.
  Future<void> playReelTick() => _chime(
        frequencies: [520.0],
        durations: [26],
        volume: 0.20,
        harmonic: 0.15,
      );

  /// Celebratory fanfare on catching a fish (extra sparkle if [rare]).
  Future<void> playCatch({bool rare = false}) => _chime(
        frequencies: rare
            ? [523.25, 659.25, 783.99, 1046.50, 1318.51, 1567.98]
            : [659.25, 783.99, 987.77, 1318.51],
        durations: rare ? [65, 65, 65, 75, 85, 250] : [65, 70, 75, 180],
        volume: rare ? 0.44 : 0.38,
        harmonic: 0.34,
      );

  /// Soft bubbly drop for watering crops.
  Future<void> playWaterDrop() => _chime(
        frequencies: [740.0, 1108.73],
        durations: [48, 95],
        volume: 0.32,
        harmonic: 0.20,
        triangle: true,
      );

  /// Warm harvest victory arpeggio.
  Future<void> playHarvest() => _chime(
        frequencies: [523.25, 659.25, 783.99, 1046.50],
        durations: [80, 80, 85, 240],
        volume: 0.40,
        harmonic: 0.32,
      );

  /// Mission claim / daily check-in reward sparkle.
  Future<void> playMissionClaim() => _chime(
        frequencies: [783.99, 987.77, 1174.66, 1567.98, 2093.00],
        durations: [55, 55, 65, 80, 220],
        volume: 0.42,
        harmonic: 0.36,
      );

  /// Level up ascending major chord fanfare.
  Future<void> playLevelUp() => _chime(
        frequencies: [523.25, 659.25, 783.99, 987.77, 1046.50, 1567.98],
        durations: [60, 60, 60, 70, 85, 260],
        volume: 0.44,
        harmonic: 0.35,
      );

  /// Gentle low thud for invalid selection or mistake.
  Future<void> playError() => _chime(
        frequencies: [220.0, 174.61],
        durations: [90, 130],
        volume: 0.30,
        harmonic: 0.12,
        triangle: true,
      );

  Future<void> _chime({
    required List<double> frequencies,
    required List<int> durations,
    double volume = 0.36,
    double harmonic = 0.25,
    bool triangle = false,
  }) async {
    if (_muted) return;
    const sampleRate = 44100;
    final samples = <int>[];
    for (var i = 0; i < frequencies.length; i++) {
      final count = (sampleRate * durations[i] / 1000).round();
      final freq = frequencies[i];
      for (var n = 0; n < count; n++) {
        final t = n / sampleRate;
        final attack = math.min(1.0, n / 120);
        final decay = math.exp(-4.0 * n / count);
        final envelope = attack * decay;
        final phase = 2 * math.pi * freq * t;
        final fundamental = triangle
            ? (2 / math.pi) * math.asin(math.sin(phase))
            : math.sin(phase);
        // Subtle 2nd & 3rd overtone gives a glossy metallic bell/chime feel.
        final overtone = math.sin(phase * 2) * harmonic +
            math.sin(phase * 3) * (harmonic * 0.35);
        final mixed = (fundamental + overtone) / (1.0 + harmonic * 1.35);
        samples.add((mixed * envelope * volume * 32767).round().clamp(-32768, 32767));
      }
    }
    await _play(_wav(samples));
  }

  Future<void> _noiseTone(double frequency, double seconds, double volume) async {
    if (_muted) return;
    final count = (44100 * seconds).round();
    final random = math.Random(19);
    final samples = List<int>.generate(count, (n) {
      final t = n / 44100;
      final envelope = math.pow(1 - n / count, 1.8).toDouble();
      final tone = math.sin(2 * math.pi * frequency * t);
      final noise = random.nextDouble() * 2 - 1;
      return ((tone * .26 + noise * .74) * envelope * volume * 32767).round();
    });
    await _play(_wav(samples));
  }

  Uint8List _wav(List<int> samples) {
    const sampleRate = 44100;
    final dataLength = samples.length * 2;
    final bytes = ByteData(44 + dataLength);
    void ascii(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        bytes.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    bytes.setUint32(4, 36 + dataLength, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little);
    bytes.setUint16(20, 1, Endian.little);
    bytes.setUint16(22, 1, Endian.little);
    bytes.setUint32(24, sampleRate, Endian.little);
    bytes.setUint32(28, sampleRate * 2, Endian.little);
    bytes.setUint16(32, 2, Endian.little);
    bytes.setUint16(34, 16, Endian.little);
    ascii(36, 'data');
    bytes.setUint32(40, dataLength, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      bytes.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return bytes.buffer.asUint8List();
  }

  Future<void> _play(Uint8List bytes) async {
    try {
      await _player.stop();
      await _player.play(BytesSource(bytes));
    } catch (_) {
      // Audio is an enhancement; game interactions remain available without it.
    }
  }

  Future<void> dispose() => _player.dispose();
}
