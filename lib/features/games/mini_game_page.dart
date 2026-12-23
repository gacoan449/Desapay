import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/audio/desapay_sound_engine.dart';
import 'services/game_backend_service.dart';
import 'widgets/living_game_widgets.dart';

const _vegetables = ['🌶️', '🍆', '🥬', '🥕', '🍅'];
const _cropStages = ['SIRAM', 'PUPUK', 'RAWAT', 'PANEN'];

enum _FishingState { idle, waiting, bite, reeling }

/// Mini-game keeps gameplay progress locally, but all DesaPay coins are
/// awarded and validated by the server.
class MiniGamePage extends StatefulWidget {
  const MiniGamePage({super.key, required this.game});
  final Map<String, dynamic> game;

  @override
  State<MiniGamePage> createState() => _MiniGamePageState();
}

class _MiniGamePageState extends State<MiniGamePage> with TickerProviderStateMixin {
  static const Map<String, String> _assets = {
    'mancing': 'assets/games/mancing_di_kali_desa.png',
    'desamart': 'assets/games/desamart.png',
    'lumbung_padi': 'assets/games/lumbung_padi_desa.png',
  };

  final _sound = DesaPaySoundEngine.instance;
  final _random = math.Random();
  final _coinTarget = GlobalKey();
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..repeat();
  Timer? _gameTimer;
  SharedPreferences? _prefs;

  int _coins = 0;
  int _coinFlight = 0;
  int _points = 0;
  String _message = '';
  bool _busy = false;
  bool _shake = false;

  // Fishing
  _FishingState _fishing = _FishingState.idle;
  int _bait = 9;
  double _fishTimer = 0;
  double _reelProgress = 0;
  final List<String> _album = [];

  // Farming
  int _cropStage = 0;
  int _energy = 8;
  int _harvests = 0;
  double _growthTimer = 0;
  double _energyRegen = 0;

  // DesaMart
  int _stock = 15;
  int _served = 0;
  int _upgrade = 0;
  List<int> _order = [];
  double _patience = 1;

  String get _id => (widget.game['id'] ?? '').toString();
  String get _template => (widget.game['template'] ?? 'desamart').toString();
  String get _storageKey => 'desapay_minigame_${_id}_';
  int get _level => 1 + _points ~/ 10;
  int get _upgradeCost => 5 * (_upgrade + 1);
  bool get _isFishing => _template == 'mancing';
  bool get _isFarming => _template == 'lumbung_padi';

  @override
  void initState() {
    super.initState();
    _newOrder();
    _loadProgress();
    _gameTimer = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick(.2));
  }

  @override
  void dispose() {
    _gameTimer?.cancel();
    _ambient.dispose();
    super.dispose();
  }

  Future<void> _loadProgress() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _prefs = prefs;
        _points = prefs.getInt('${_storageKey}points') ?? 0;
        _bait = prefs.getInt('${_storageKey}bait') ?? 9;
        _album
          ..clear()
          ..addAll(prefs.getStringList('${_storageKey}album') ?? const []);
        _cropStage = prefs.getInt('${_storageKey}cropStage') ?? 0;
        _energy = prefs.getInt('${_storageKey}energy') ?? 8;
        _harvests = prefs.getInt('${_storageKey}harvests') ?? 0;
        _stock = prefs.getInt('${_storageKey}stock') ?? 15;
        _served = prefs.getInt('${_storageKey}served') ?? 0;
        _upgrade = prefs.getInt('${_storageKey}upgrade') ?? 0;
      });
    } catch (error) {
      debugPrint('Mini-game progress load failed: $error');
    }
    try {
      final wallet = await GameBackendService.wallet();
      if (mounted) setState(() => _coins = (wallet['coinBalance'] as num?)?.toInt() ?? 0);
    } catch (error) {
      debugPrint('Mini-game wallet read failed: $error');
    }
  }

  Future<void> _saveProgress() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await Future.wait([
      prefs.setInt('${_storageKey}points', _points),
      prefs.setInt('${_storageKey}bait', _bait),
      prefs.setStringList('${_storageKey}album', _album),
      prefs.setInt('${_storageKey}cropStage', _cropStage),
      prefs.setInt('${_storageKey}energy', _energy),
      prefs.setInt('${_storageKey}harvests', _harvests),
      prefs.setInt('${_storageKey}stock', _stock),
      prefs.setInt('${_storageKey}served', _served),
      prefs.setInt('${_storageKey}upgrade', _upgrade),
    ]);
  }

  void _setMessage(String message) {
    if (mounted) setState(() => _message = message);
  }

  void _tick(double dt) {
    if (!mounted || _busy) return;
    String? message;
    var fishEscaped = false;
    setState(() {
      if (_isFishing && _fishing == _FishingState.waiting) {
        _fishTimer -= dt;
        if (_fishTimer <= 0) {
          _fishing = _FishingState.bite;
          _fishTimer = 2.2;
          message = 'IKAN MENYAMBAR! TARIK SEKARANG!';
        }
      } else if (_isFishing && _fishing == _FishingState.bite) {
        _fishTimer -= dt;
        if (_fishTimer <= 0) {
          _fishing = _FishingState.idle;
          fishEscaped = true;
          message = 'Terlambat, ikannya kabur. Coba lagi!';
        }
      } else if (_isFishing && _fishing == _FishingState.reeling) {
        _reelProgress = math.max(0, _reelProgress - dt * .24).toDouble();
        if (_reelProgress <= 0) {
          _fishing = _FishingState.idle;
          fishEscaped = true;
          message = 'Senar kendur, ikannya lepas.';
        }
      } else if (_isFarming) {
        if (_growthTimer > 0) _growthTimer = math.max(0, _growthTimer - dt).toDouble();
        if (_energy < 8) {
          _energyRegen += dt;
          if (_energyRegen >= 30) {
            _energyRegen = 0;
            _energy++;
            _saveProgress();
          }
        }
      } else {
        _patience = math.max(0, _patience - dt / (14 + _upgrade * 3)).toDouble();
        if (_patience <= 0) {
          _newOrder();
          message = 'Pembeli baru datang. Cepat layani pesanannya!';
        }
      }
    });
    final statusMessage = message;
    if (statusMessage != null) _setMessage(statusMessage);
    if (fishEscaped) _saveProgress();
  }

  void _newOrder() {
    _order = List.generate(1 + _random.nextInt(3), (_) => _random.nextInt(_vegetables.length));
    _patience = 1;
  }

  Future<void> _awardCoins() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final baseReward = ((widget.game['rewardPerTap'] as num?)?.toInt() ?? 5).clamp(1, 1000);
      final result = await GameBackendService.award(_id, baseReward);
      final earned = (result['awarded'] as num?)?.toInt() ?? 0;
      if (!mounted) return;
      if (earned <= 0) {
        _setMessage('Batas koin harian tercapai. Permainan tetap bisa dilanjutkan.');
        return;
      }
      setState(() {
        _coins = (result['coinBalance'] as num?)?.toInt() ?? _coins + earned;
        _coinFlight++;
        _message = '+$earned Koin DesaPay!';
        _shake = true;
      });
      await _sound.playCoin();
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (mounted) setState(() => _shake = false);
    } catch (error) {
      debugPrint('Mini-game award failed ($_id): $error');
      if (mounted) _setMessage('Koin belum masuk. Periksa koneksi lalu coba lagi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _mainAction() {
    if (_isFishing) {
      _fishAction();
    } else if (_isFarming) {
      _farmAction();
    } else {
      _serveCustomer();
    }
  }

  void _fishAction() {
    switch (_fishing) {
      case _FishingState.idle:
        if (_bait <= 0) {
          _setMessage('Umpan habis. Isi ulang lewat tombol Umpan.');
          return;
        }
        setState(() {
          _bait--;
          _fishing = _FishingState.waiting;
          _fishTimer = 2.5 + _random.nextDouble() * 2.5;
          _message = 'Kail dilempar. Perhatikan pelampung!';
        });
        _sound.playSplash();
        _saveProgress();
        break;
      case _FishingState.waiting:
        setState(() {
          _fishing = _FishingState.idle;
          _message = 'Jangan tarik sebelum pelampung bergerak.';
        });
        _saveProgress();
        break;
      case _FishingState.bite:
        setState(() {
          _fishing = _FishingState.reeling;
          _reelProgress = .34;
          _message = 'Ketuk GULUNG secepatnya!';
        });
        break;
      case _FishingState.reeling:
        setState(() => _reelProgress = math.min(1, _reelProgress + .18).toDouble());
        if (_reelProgress >= 1) {
          final roll = _random.nextInt(100);
          final fish = roll < 5 ? 'Ikan Mas Legendaris' : roll < 20 ? 'Gurame' : roll < 55 ? 'Nila' : 'Lele';
          setState(() {
            _fishing = _FishingState.idle;
            _album.add(fish);
            _points += 2;
            _message = 'Dapat $fish!';
          });
          _sound.playCatch(rare: roll < 5);
          _saveProgress();
          _awardCoins();
        }
        break;
    }
  }

  void _farmAction() {
    if (_growthTimer > 0) {
      _setMessage('Tunggu tanaman selesai tumbuh.');
      return;
    }
    if (_energy <= 0) {
      _setMessage('Energi habis. Pulih satu setiap 30 detik.');
      return;
    }
    final harvest = _cropStage == 3;
    setState(() {
      _energy--;
      _points++;
      _cropStage = (_cropStage + 1) % 4;
      _growthTimer = 2.5;
      if (harvest) _harvests++;
      _message = harvest ? 'Panen masuk lumbung!' : 'Tahap berikutnya: ${_cropStages[_cropStage]}.';
    });
    if (harvest) {
      _sound.playHarvest();
      _awardCoins();
    } else {
      _sound.playWaterDrop();
    }
    _saveProgress();
  }

  void _pickVegetable(int item) {
    if (_order.contains(item)) {
      if (_stock <= 0) {
        _setMessage('Stok habis. Isi ulang lewat menu Stok.');
        return;
      }
      setState(() {
        _order.remove(item);
        _stock--;
        _message = _order.isEmpty ? 'Pesanan lengkap. Tekan LAYANI!' : 'Sayur dimasukkan ke pesanan.';
      });
      _saveProgress();
    } else {
      setState(() => _patience = math.max(0, _patience - .12).toDouble());
      _setMessage('Sayur itu tidak dipesan.');
    }
  }

  void _serveCustomer() {
    if (_order.isNotEmpty) {
      _setMessage('Pilih sayur sesuai pesanan terlebih dahulu.');
      return;
    }
    _sound.playCashRegister();
    setState(() {
      _served++;
      _points += 2;
      _message = 'Pesanan selesai. Pembeli senang!';
      _newOrder();
    });
    _saveProgress();
    if (_served % 3 == 0) _awardCoins();
  }

  void _dockAction(int index) {
    if (_isFishing) {
      if (index == 0) {
        if (_fishing != _FishingState.idle) return;
        if (_bait >= 9) {
          _setMessage('Umpan masih penuh.');
          return;
        }
        setState(() => _bait = 9);
        _saveProgress();
        _setMessage('Umpan berhasil diisi.');
      } else if (index == 1) {
        if (_fishing == _FishingState.idle) _fishAction();
      } else {
        final counts = <String, int>{};
        for (final fish in _album) {
          counts[fish] = (counts[fish] ?? 0) + 1;
        }
        _showInfoSheet('Album ikan', counts.isEmpty ? 'Belum ada tangkapan.' : counts.entries.map((e) => '${e.key}: ${e.value}').join('\n'));
      }
      return;
    }
    if (_isFarming) {
      _farmAction();
      return;
    }
    if (index == 0) {
      _showInfoSheet('Pesanan DesaMart', 'Pembeli dilayani: $_served. Setiap 3 pesanan selesai memberi kesempatan mendapat koin.');
    } else if (index == 1) {
      setState(() => _stock = 15 + _upgrade * 5);
      _saveProgress();
      _setMessage('Stok lapak sudah diisi ulang.');
    } else {
      final spent = _upgrade * (_upgrade + 1) * 5 ~/ 2;
      final available = _points - spent;
      if (available < _upgradeCost) {
        _setMessage('Upgrade butuh $_upgradeCost poin. Poin tersedia: $available.');
        return;
      }
      setState(() => _upgrade++);
      _saveProgress();
      _setMessage('Lapak naik ke level ${_upgrade + 1}. Pembeli lebih sabar!');
    }
  }

  void _showInfoSheet(String title, String body) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ListTile(title: Text(title), subtitle: Text(body)),
        ),
      ),
    );
  }

  Widget _scene() {
    final asset = _assets[_id];
    final cleanAsset = switch (_id) {
      'desamart' => 'assets/games/desamart_bg_clean.png',
      'mancing' => 'assets/games/mancing_di_kali_desa_bg_clean.png',
      'lumbung_padi' => 'assets/games/lumbung_padi_desa_bg_clean.png',
      _ => null,
    };
    final imageUrl = (widget.game['imageUrl'] ?? '').toString();
    Widget fallback() => Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF9BDDEB), Color(0xFF84BD77), Color(0xFFE4C27A)],
        ),
      ),
      child: Center(
        child: LivingFloat(
          child: Icon(
            _isFishing ? Icons.phishing_rounded : _isFarming ? Icons.agriculture_rounded : Icons.storefront_rounded,
            size: 150,
            color: Colors.white.withValues(alpha: .7),
          ),
        ),
      ),
    );
    if (asset == null && !imageUrl.startsWith('https://')) return fallback();
    Widget image() {
      if (asset == null) return CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => fallback());
      return Image.asset(
        cleanAsset ?? asset,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Image.asset(
          asset,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => imageUrl.startsWith('https://')
              ? CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => fallback())
              : fallback(),
        ),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      image(),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x55203C4E), Colors.transparent, Color(0xAA102B32)],
            stops: [0, .38, 1],
          ),
        ),
      ),
      if (_isFishing)
        Positioned(
          left: 0, right: 0, bottom: 110,
          child: LivingFloat(
            phase: .7,
            amplitude: 4,
            child: Icon(Icons.waves_rounded, size: 100, color: Colors.white.withValues(alpha: .13)),
          ),
        ),
    ]);
  }

  Widget _marketCharacters() => Stack(fit: StackFit.expand, children: [
    Align(
      alignment: const Alignment(0, -.27),
      child: LivingFloat(
        child: Text('🧑‍🌾', style: TextStyle(fontSize: MediaQuery.sizeOf(context).width * .17)),
      ),
    ),
    Align(
      alignment: Alignment(.68, -.25),
      child: LivingFloat(phase: 1, child: Text(_patience > .35 ? '🙂' : '😠', style: const TextStyle(fontSize: 48))),
    ),
    Align(
      alignment: const Alignment(0, .02),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(color: const Color(0xFFFFF4D8), borderRadius: BorderRadius.circular(16)),
        child: Text(
          _order.isEmpty ? 'Pesanan lengkap ✓' : 'Pesanan: ${_order.map((i) => _vegetables[i]).join(' ')}',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF17324D)),
        ),
      ),
    ),
    Align(
      alignment: const Alignment(0, .29),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (var i = 0; i < _vegetables.length; i++)
            BouncyGameButton(
              onTap: _busy ? null : () => _pickVegetable(i),
              child: Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(color: const Color(0xFFFFF4D8), borderRadius: BorderRadius.circular(14)),
                child: Text(_vegetables[i], style: const TextStyle(fontSize: 26)),
              ),
            ),
        ],
      ),
    ),
  ]);

  @override
  Widget build(BuildContext context) {
    final title = (widget.game['title'] ?? 'Game DesaPay').toString();
    final actionLabel = _isFishing
        ? switch (_fishing) {
            _FishingState.idle => 'LEMPAR',
            _FishingState.waiting => 'TUNGGU',
            _FishingState.bite => 'TARIK!',
            _FishingState.reeling => 'GULUNG!',
          }
        : _isFarming ? _cropStages[_cropStage] : 'LAYANI';
    final progress = _isFishing
        ? (_fishing == _FishingState.reeling ? _reelProgress : _fishing == _FishingState.bite ? (_fishTimer / 2.2).clamp(0.0, 1.0) : null)
        : _isFarming
            ? (_growthTimer > 0 ? (1 - _growthTimer / 2.5) : null)
            : _patience;
    return Scaffold(
      backgroundColor: const Color(0xFF6D9E83),
      body: Stack(fit: StackFit.expand, children: [
        Positioned.fill(child: MicroScreenShake(active: _shake, child: RepaintBoundary(child: _scene()))),
        Positioned.fill(child: IgnorePointer(child: AnimatedBuilder(animation: _ambient, builder: (_, __) => CustomPaint(painter: _MiniGameAmbientPainter(_ambient.value))))),
        if (!_isFishing && !_isFarming) Positioned.fill(child: _marketCharacters()),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Column(children: [
              GameTopHud(
                name: 'DesaPay', level: _level, xp: _points % 10, xpMax: 10,
                coins: _coins, coinKey: _coinTarget, muted: _sound.muted,
                onSound: () => setState(() => _sound.setMuted(!_sound.muted)),
                onBack: () => Navigator.of(context).pop(),
              ),
              const Spacer(),
              if (_isFarming) Text('Lumbung: $_harvests panen  •  Energi: $_energy/8', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, shadows: [Shadow(color: Colors.black54, blurRadius: 8)])),
              if (_message.isNotEmpty) FloatingSpeechBubble(text: _message),
              const SizedBox(height: 8),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black54, blurRadius: 10)])),
              if (progress != null) Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: ClipRRect(borderRadius: BorderRadius.circular(20), child: LinearProgressIndicator(value: progress.clamp(0.0, 1.0).toDouble(), minHeight: 7, backgroundColor: Colors.white30, valueColor: const AlwaysStoppedAnimation(Color(0xFFFFD36B)))),
              ),
              const Spacer(),
              GameBottomDock(
                actions: _isFishing
                    ? const [(Icons.catching_pokemon_rounded, 'Umpan'), (Icons.water_rounded, 'Kail'), (Icons.menu_book_rounded, 'Album')]
                    : _isFarming
                        ? const [(Icons.water_drop_rounded, 'Siram'), (Icons.grass_rounded, 'Pupuk'), (Icons.agriculture_rounded, 'Rawat')]
                        : const [(Icons.shopping_basket_rounded, 'Pesanan'), (Icons.inventory_2_rounded, 'Stok'), (Icons.trending_up_rounded, 'Upgrade')],
                label: _busy ? '...' : actionLabel,
                stock: _isFishing ? 'Umpan x$_bait' : _isFarming ? 'Energi $_energy/8' : 'Stok x$_stock',
                enabled: !_busy && (!_isFishing || _fishing != _FishingState.waiting),
                onAction: _mainAction,
                onSelect: _dockAction,
              ),
            ]),
          ),
        ),
        Positioned.fill(child: FlyingCoinOverlay(trigger: _coinFlight, target: _coinTarget)),
      ]),
    );
  }
}

class _MiniGameAmbientPainter extends CustomPainter {
  const _MiniGameAmbientPainter(this.phase);
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFFFFF0B7).withValues(alpha: .08 + .04 * math.sin(phase * math.pi * 2));
    for (var i = 0; i < 14; i++) {
      final x = (i * 79.0 + phase * size.width * .12) % size.width;
      final y = (i * 137.0) % size.height;
      canvas.drawCircle(Offset(x, y), i % 4 == 0 ? 2 : 1, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MiniGameAmbientPainter oldDelegate) => oldDelegate.phase != phase;
}
