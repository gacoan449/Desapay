import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// Procedural audio: PCM samples and a WAV container are generated in memory.
/// No MP3/WAV assets are bundled with the application.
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

  Future<void> playCoin() => _sequence([987.77, 1318.51], [75, 115]);
  Future<void> playCashRegister() => _sequence([1046.50, 1318.51, 1567.98], [65, 75, 130]);
  Future<void> playSplash() => _noiseTone(230, 0.18, 0.12);
  Future<void> playCatch({bool rare = false}) => _sequence(
    rare ? [783.99, 987.77, 1174.66, 1567.98] : [659.25, 783.99, 987.77],
    rare ? [90, 90, 90, 210] : [85, 85, 160],
  );
  Future<void> playWaterDrop() => _sequence([880, 1174.66], [45, 85], triangle: true);
  Future<void> playHarvest() => _sequence([523.25, 659.25, 783.99, 1046.50], [100, 100, 100, 230]);

  Future<void> _sequence(List<double> frequencies, List<int> durations, {bool triangle = false}) async {
    if (_muted) return;
    final samples = <int>[];
    for (var i = 0; i < frequencies.length; i++) {
      final count = (44100 * durations[i] / 1000).round();
      for (var n = 0; n < count; n++) {
        final t = n / 44100;
        final envelope = math.min(1.0, n / 180) * math.exp(-4.2 * n / count);
        final phase = 2 * math.pi * frequencies[i] * t;
        final wave = triangle ? (2 / math.pi) * math.asin(math.sin(phase)) : math.sin(phase);
        samples.add((wave * envelope * 0.42 * 32767).round().clamp(-32768, 32767));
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
      final envelope = math.pow(1 - n / count, 2).toDouble();
      final tone = math.sin(2 * math.pi * frequency * t);
      final noise = random.nextDouble() * 2 - 1;
      return ((tone * .22 + noise * .78) * envelope * volume * 32767).round();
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
    ascii(0, 'RIFF'); bytes.setUint32(4, 36 + dataLength, Endian.little);
    ascii(8, 'WAVE'); ascii(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little); bytes.setUint16(20, 1, Endian.little);
    bytes.setUint16(22, 1, Endian.little); bytes.setUint32(24, sampleRate, Endian.little);
    bytes.setUint32(28, sampleRate * 2, Endian.little); bytes.setUint16(32, 2, Endian.little);
    bytes.setUint16(34, 16, Endian.little); ascii(36, 'data');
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
