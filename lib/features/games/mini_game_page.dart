import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/audio/desapay_sound_engine.dart';
import 'services/game_backend_service.dart';
import 'services/game_progress_store.dart';
import 'widgets/desamart_scene_overlay.dart';
import 'widgets/farming_scene_overlay.dart';
import 'widgets/fishing_scene_overlay.dart';
import 'widgets/living_game_widgets.dart';

const _vegetables = ['🌶️', '🍆', '🥬', '🥕', '🍅'];
const _cropStages = ['SIRAM', 'PUPUK', 'RAWAT', 'PANEN'];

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
  Timer? _gameTimer;
  Timer? _catchCardTimer;
  SharedPreferences? _prefs;

  int _coins = 0;
  int _coinFlight = 0;
  int _coinPulse = 0;
  int _burstTrigger = 0;
  Color _burstColor = const Color(0xFFFFD36B);
  int _popupTrigger = 0;
  String _popupText = '';
  int _points = 0;
  String _message = '';
  bool _busy = false;
  bool _shake = false;

  // Catch celebration card
  String? _catchTitle;
  bool _catchLegendary = false;

  // Fishing
  FishingPhase _fishing = FishingPhase.idle;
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
  int _combo = 0;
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
    _gameTimer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick(.1));
  }

  @override
  void dispose() {
    _gameTimer?.cancel();
    _catchCardTimer?.cancel();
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

  void _triggerPopup(String text, {Color burstColor = const Color(0xFFFFD36B), bool burst = true}) {
    setState(() {
      _popupText = text;
      _popupTrigger++;
      if (burst) {
        _burstColor = burstColor;
        _burstTrigger++;
      }
    });
  }

  void _showCatchCard(String fish, {required bool legendary}) {
    _catchCardTimer?.cancel();
    setState(() {
      _catchTitle = fish;
      _catchLegendary = legendary;
    });
    _catchCardTimer = Timer(const Duration(milliseconds: 1900), () {
      if (mounted) setState(() => _catchTitle = null);
    });
  }

  void _tick(double dt) {
    if (!mounted || _busy) return;
    String? message;
    var fishEscaped = false;
    var triggerBiteHaptic = false;
    setState(() {
      if (_isFishing && _fishing == FishingPhase.waiting) {
        _fishTimer -= dt;
        if (_fishTimer <= 0) {
          _fishing = FishingPhase.bite;
          _fishTimer = 2.4;
          message = 'IKAN MENYAMBAR! TARIK SEKARANG!';
          triggerBiteHaptic = true;
        }
      } else if (_isFishing && _fishing == FishingPhase.bite) {
        _fishTimer -= dt;
        if (_fishTimer <= 0) {
          _fishing = FishingPhase.idle;
          fishEscaped = true;
          message = 'Terlambat, ikannya kabur. Coba lagi!';
        }
      } else if (_isFishing && _fishing == FishingPhase.reeling) {
        _reelProgress = math.max(0, _reelProgress - dt * .22).toDouble();
        if (_reelProgress <= 0) {
          _fishing = FishingPhase.idle;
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
          _combo = 0;
          _newOrder();
          message = 'Pembeli baru datang. Cepat layani pesanannya!';
        }
      }
    });
    if (triggerBiteHaptic) {
      HapticFeedback.mediumImpact();
      _sound.playBiteAlert();
    }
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
        _coinPulse++;
        _message = '+$earned Koin DesaPay!';
        _shake = true;
      });
      _triggerPopup('+$earned Koin!', burstColor: const Color(0xFFFFD36B));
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
      case FishingPhase.idle:
        if (_bait <= 0) {
          _setMessage('Umpan habis. Isi ulang lewat tombol Umpan.');
          return;
        }
        HapticFeedback.lightImpact();
        setState(() {
          _bait--;
          _fishing = FishingPhase.waiting;
          _fishTimer = 2.2 + _random.nextDouble() * 2.4;
          _message = 'Kail dilempar. Perhatikan pelampung!';
        });
        _sound.playSplash();
        _saveProgress();
        break;
      case FishingPhase.waiting:
        setState(() {
          _fishing = FishingPhase.idle;
          _message = 'Jangan tarik sebelum pelampung bergerak.';
        });
        _saveProgress();
        break;
      case FishingPhase.bite:
        HapticFeedback.mediumImpact();
        setState(() {
          _fishing = FishingPhase.reeling;
          _reelProgress = .36;
          _message = 'Ketuk GULUNG secepatnya!';
        });
        _triggerPopup('KENA!', burstColor: Colors.lightBlueAccent);
        break;
      case FishingPhase.reeling:
        HapticFeedback.selectionClick();
        _sound.playReelTick();
        setState(() => _reelProgress = math.min(1, _reelProgress + .19).toDouble());
        if (_reelProgress >= 1) {
          final roll = _random.nextInt(100);
          final legendary = roll < 5;
          final fish = legendary
              ? 'Ikan Mas Legendaris'
              : roll < 20
                  ? 'Gurame'
                  : roll < 55
                      ? 'Nila'
                      : 'Lele';
          setState(() {
            _fishing = FishingPhase.idle;
            _album.add(fish);
            _points += 2;
            _message = 'Dapat $fish!';
          });
          HapticFeedback.heavyImpact();
          _showCatchCard(fish, legendary: legendary);
          _triggerPopup(
            legendary ? 'LEGENDARIS!' : 'DAPAT IKAN!',
            burstColor: legendary ? const Color(0xFFFFD36B) : const Color(0xFF4FC3F7),
          );
          _sound.playCatch(rare: legendary);
          GameProgressStore.instance.incrementMission('fish');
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
    HapticFeedback.mediumImpact();
    setState(() {
      _energy--;
      _points++;
      _cropStage = (_cropStage + 1) % 4;
      _growthTimer = 2.5;
      if (harvest) _harvests++;
      _message = harvest ? 'Panen masuk lumbung!' : 'Tahap berikutnya: ${_cropStages[_cropStage]}.';
    });
    if (harvest) {
      _triggerPopup('PANEN!', burstColor: const Color(0xFFFFD36B));
      _sound.playHarvest();
      GameProgressStore.instance.incrementMission('harvest');
      _awardCoins();
    } else {
      _triggerPopup(
        _cropStage == 1 ? '+Siram' : '+Nutrisi',
        burstColor: const Color(0xFF66BB6A),
      );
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
      HapticFeedback.selectionClick();
      _sound.playTap();
      setState(() {
        _order.remove(item);
        _stock--;
        _message = _order.isEmpty ? 'Pesanan lengkap. Tekan LAYANI!' : 'Sayur dimasukkan ke pesanan.';
      });
      _saveProgress();
    } else {
      HapticFeedback.heavyImpact();
      _sound.playError();
      setState(() {
        _patience = math.max(0, _patience - .12).toDouble();
        _combo = 0;
      });
      _setMessage('Sayur itu tidak dipesan.');
    }
  }

  void _serveCustomer() {
    if (_order.isNotEmpty) {
      _setMessage('Pilih sayur sesuai pesanan terlebih dahulu.');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _served++;
      _combo++;
      _points += 2;
      _message = _combo >= 2
          ? 'Hebat! Combo x$_combo!'
          : 'Pesanan selesai. Pembeli senang!';
      _newOrder();
    });
    if (_combo >= 2) {
      _sound.playCombo(_combo);
    } else {
      _sound.playCashRegister();
    }
    GameProgressStore.instance.incrementMission('serve');
    _triggerPopup(
      _combo >= 2 ? 'COMBO x$_combo!' : 'TERLAYANI!',
      burstColor: const Color(0xFF2EC4B6),
    );
    _saveProgress();
    if (_served % 3 == 0) _awardCoins();
  }

  void _dockAction(int index) {
    if (_isFishing) {
      if (index == 0) {
        if (_fishing != FishingPhase.idle) return;
        if (_bait >= 9) {
          _setMessage('Umpan masih penuh.');
          return;
        }
        setState(() => _bait = 9);
        _saveProgress();
        _setMessage('Umpan berhasil diisi.');
      } else if (index == 1) {
        if (_fishing == FishingPhase.idle) _fishAction();
      } else {
        final counts = <String, int>{};
        for (final fish in _album) {
          counts[fish] = (counts[fish] ?? 0) + 1;
        }
        _showInfoSheet(
          'Album Ikan (${_album.length})',
          counts.isEmpty
              ? 'Belum ada tangkapan. Lempar kail dulu yuk!'
              : counts.entries.map((e) => '🐟 ${e.key}: ${e.value}x').join('\n'),
        );
      }
      return;
    }
    if (_isFarming) {
      _farmAction();
      return;
    }
    if (index == 0) {
      _showInfoSheet(
        'Pesanan DesaMart',
        'Pembeli dilayani: $_served\nCombo saat ini: x$_combo\nSetiap 3 pesanan selesai berkesempatan mendapat Koin DesaPay.',
      );
    } else if (index == 1) {
      setState(() => _stock = 15 + _upgrade * 5);
      _saveProgress();
      _triggerPopup('STOK PENUH!', burstColor: Colors.lightBlueAccent, burst: false);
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
      _sound.playLevelUp();
      _triggerPopup('LEVEL UP!', burstColor: const Color(0xFFFFD36B));
      _setMessage('Lapak naik ke level ${_upgrade + 1}. Pembeli lebih sabar!');
    }
  }

  void _showInfoSheet(String title, String body) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF10243D))),
              const SizedBox(height: 10),
              Text(body, style: const TextStyle(fontSize: 14, height: 1.5, color: Colors.black87)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scene() {
    final asset = _assets[_id];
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
                _isFishing
                    ? Icons.phishing_rounded
                    : _isFarming
                        ? Icons.agriculture_rounded
                        : Icons.storefront_rounded,
                size: 150,
                color: Colors.white.withValues(alpha: .7),
              ),
            ),
          ),
        );

    Widget image() {
      if (asset != null) {
        return Image.asset(
          asset,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => imageUrl.startsWith('https://')
              ? CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => fallback())
              : fallback(),
        );
      }
      if (imageUrl.startsWith('https://')) {
        return CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => fallback());
      }
      return fallback();
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        KenBurnsBackdrop(
          scaleDelta: 0.06,
          panOffset: 10,
          duration: const Duration(seconds: 16),
          child: image(),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x7010243D), Color(0x1810243D), Color(0xBB0C2135)],
              stops: [0, .42, 1],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final actionLabel = _isFishing
        ? switch (_fishing) {
            FishingPhase.idle => 'LEMPAR',
            FishingPhase.waiting => 'TUNGGU',
            FishingPhase.bite => 'TARIK!',
            FishingPhase.reeling => 'GULUNG!',
          }
        : _isFarming
            ? _cropStages[_cropStage]
            : 'LAYANI';

    final actionIcon = _isFishing
        ? switch (_fishing) {
            FishingPhase.idle => Icons.phishing_rounded,
            FishingPhase.waiting => Icons.hourglass_top_rounded,
            FishingPhase.bite => Icons.priority_high_rounded,
            FishingPhase.reeling => Icons.sync_rounded,
          }
        : _isFarming
            ? (_cropStage == 3 ? Icons.agriculture_rounded : Icons.water_drop_rounded)
            : Icons.check_circle_outline_rounded;

    final shouldHighlight = _isFishing
        ? (_fishing == FishingPhase.bite || _fishing == FishingPhase.reeling)
        : _isFarming
            ? (_cropStage == 3 && _growthTimer <= 0 && _energy > 0)
            : _order.isEmpty;

    final progress = _isFishing
        ? (_fishing == FishingPhase.reeling
            ? _reelProgress
            : _fishing == FishingPhase.bite
                ? (_fishTimer / 2.4).clamp(0.0, 1.0)
                : null)
        : _isFarming
            ? (_growthTimer > 0 ? (1 - _growthTimer / 2.5) : null)
            : null;

    return Scaffold(
      backgroundColor: const Color(0xFF10243D),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: MicroScreenShake(
              active: _shake,
              child: RepaintBoundary(child: _scene()),
            ),
          ),
          const Positioned.fill(child: AmbientSunbeamOverlay(particles: 22)),
          // Interactive game-specific animated overlay
          if (_isFishing)
            Positioned.fill(
              child: FishingSceneOverlay(
                phase: _fishing,
                reelProgress: _reelProgress,
                biteTimeRatio: (_fishTimer / 2.4).clamp(0.0, 1.0),
                albumCount: _album.length,
                onTapWater: () {
                  if (!_busy) _fishAction();
                },
              ),
            )
          else if (_isFarming)
            Positioned.fill(
              child: FarmingSceneOverlay(
                cropStage: _cropStage,
                energy: _energy,
                harvests: _harvests,
                growthProgress: _growthTimer > 0 ? (1 - _growthTimer / 2.5).clamp(0.0, 1.0) : 1.0,
                isGrowing: _growthTimer > 0,
                onPlotTap: () {
                  if (!_busy) _farmAction();
                },
              ),
            )
          else
            Positioned.fill(
              child: DesaMartSceneOverlay(
                vegetables: _vegetables,
                order: _order,
                patience: _patience,
                served: _served,
                upgradeLevel: _upgrade + 1,
                busy: _busy,
                combo: _combo,
                onPick: _pickVegetable,
              ),
            ),
          // Celebratory burst & floating text
          Positioned.fill(
            child: ParticleBurstOverlay(
              trigger: _burstTrigger,
              color: _burstColor,
            ),
          ),
          Positioned.fill(
            child: FloatingRewardPopup(
              trigger: _popupTrigger,
              text: _popupText,
            ),
          ),
          // Catch Foil Card Celebration
          if (_catchTitle != null)
            Center(
              child: IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(_catchTitle),
                  tween: Tween(begin: 0.4, end: 1.0),
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.elasticOut,
                  builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
                  child: FoilRewardCard(
                    title: _catchTitle!,
                    subtitle: _catchLegendary ? 'Tangkapan Legendaris!' : 'Masuk ke Album Ikan',
                    legendary: _catchLegendary,
                  ),
                ),
              ),
            ),
          // HUD Layer
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(
                children: [
                  GameTopHud(
                    name: 'DesaPay',
                    level: _level,
                    xp: _points % 10,
                    xpMax: 10,
                    coins: _coins,
                    coinPulse: _coinPulse,
                    coinKey: _coinTarget,
                    muted: _sound.muted,
                    onSound: () => setState(() => _sound.setMuted(!_sound.muted)),
                    onBack: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  if (_message.isNotEmpty) FloatingSpeechBubble(text: _message),
                  if (progress != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 8, 26, 2),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: LinearProgressIndicator(
                          value: progress.clamp(0.0, 1.0).toDouble(),
                          minHeight: 7,
                          backgroundColor: Colors.white24,
                          valueColor: const AlwaysStoppedAnimation(Color(0xFFFFD36B)),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  GameBottomDock(
                    actions: _isFishing
                        ? const [
                            (Icons.catching_pokemon_rounded, 'Umpan'),
                            (Icons.water_rounded, 'Kail'),
                            (Icons.menu_book_rounded, 'Album'),
                          ]
                        : _isFarming
                            ? const [
                                (Icons.water_drop_rounded, 'Siram'),
                                (Icons.grass_rounded, 'Pupuk'),
                                (Icons.agriculture_rounded, 'Rawat'),
                              ]
                            : const [
                                (Icons.shopping_basket_rounded, 'Pesanan'),
                                (Icons.inventory_2_rounded, 'Stok'),
                                (Icons.trending_up_rounded, 'Upgrade'),
                              ],
                    label: _busy ? '...' : actionLabel,
                    actionIcon: actionIcon,
                    highlight: shouldHighlight,
                    stock: _isFishing
                        ? 'Umpan x$_bait'
                        : _isFarming
                            ? 'Energi $_energy/8'
                            : 'Stok x$_stock',
                    enabled: !_busy && (!_isFishing || _fishing != FishingPhase.waiting),
                    onAction: _mainAction,
                    onSelect: _dockAction,
                  ),
                ],
              ),
            ),
          ),
          Positioned.fill(
            child: FlyingCoinOverlay(trigger: _coinFlight, target: _coinTarget),
          ),
        ],
      ),
    );
  }
}
