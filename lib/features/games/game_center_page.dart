import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/audio/desapay_sound_engine.dart';
import 'services/game_backend_service.dart';
import 'widgets/living_game_widgets.dart';

const _navy = Color(0xFF10243D);
const _blue = Color(0xFF1769D2);

class GameCenterPage extends StatefulWidget {
  const GameCenterPage({super.key});
  @override
  State<GameCenterPage> createState() => _GameCenterPageState();
}

class _GameCenterPageState extends State<GameCenterPage> {
  static const Map<String, String> _nativeGameAssets = {
    'mancing': 'assets/games/mancing_di_kali_desa.png',
    'desamart': 'assets/games/desamart.png',
    'lumbung_padi': 'assets/games/lumbung_padi_desa.png',
  };

  static String? _localGameAsset(String id) => _nativeGameAssets[id];

  List<Map<String, dynamic>> _composeGames(List<Map<String, dynamic>> configured) {
    final byId = {for (final game in configured) (game['id'] ?? '').toString(): game};
    final result = <Map<String, dynamic>>[];
    for (final nativeGame in _defaults) {
      final id = nativeGame['id']!.toString();
      final override = byId.remove(id);
      if (override?['enabled'] == false) continue;
      result.add({...nativeGame, if (override != null) ...override, 'id': id});
    }
    result.addAll(byId.values.where((game) => game['enabled'] != false));
    return result;
  }
  final _sound = DesaPaySoundEngine.instance;
  String? _busyGame;
  String? _message;
  DateTime? _nextExpiry;
  int? _activeCoins;

  @override
  void initState() {
    super.initState();
    _refreshCoinWallet();
  }

  Future<void> _refreshCoinWallet() async {
    try {
      final result = await GameBackendService.wallet();
      if (!mounted) return;
      setState(() {
        _activeCoins = (result['activeCoins'] as num?)?.toInt() ?? 0;
        final raw = result['nextExpiry'];
        _nextExpiry = raw is num ? DateTime.fromMillisecondsSinceEpoch(raw.toInt()) : raw is String ? DateTime.tryParse(raw) : null;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F7FC),
    appBar: AppBar(
      title: const Text('Game DesaPay', style: TextStyle(fontWeight: FontWeight.w800)),
      actions: [IconButton(
        tooltip: _sound.muted ? 'Aktifkan suara' : 'Matikan suara',
        onPressed: () => setState(() => _sound.setMuted(!_sound.muted)),
        icon: Icon(_sound.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
      ), const SizedBox(width: 8)],
    ),
    body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: GameBackendService.profile(),
      builder: (context, profile) {
        final coins = (profile.data?.data()?['coin_balance'] as num?)?.toInt() ?? 0;
        return StreamBuilder<List<Map<String, dynamic>>>(
          stream: GameBackendService.games(),
          builder: (context, snapshot) {
            final games = _composeGames(snapshot.data ?? const []);
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _wallet(coins),
                if (_nextExpiry != null) Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text('Koin aktif: ${_activeCoins ?? coins} • Koin terdekat hangus: ${_nextExpiry!.toLocal().day.toString().padLeft(2, '0')}/${_nextExpiry!.toLocal().month.toString().padLeft(2, '0')}/${_nextExpiry!.toLocal().year}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                ),
                const SizedBox(height: 10),
                Row(children: [Expanded(child: OutlinedButton.icon(onPressed: _claimCheckin, icon: const Icon(Icons.calendar_today_rounded), label: const Text('Check-in harian'))), const SizedBox(width: 8), Expanded(child: OutlinedButton.icon(onPressed: _redeem, icon: const Icon(Icons.redeem_rounded), label: const Text('Tukar Koin')))]),
                const SizedBox(height: 18),
                Row(children: [const Expanded(child: Text('Pilih permainan', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _navy))), Text('${games.length} game', style: const TextStyle(color: Colors.black54))]),
                const SizedBox(height: 12),
                for (final game in games) _gameCard(game),
                const SizedBox(height: 6),
                const Text('Riwayat penukaran', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                StreamBuilder<List<Map<String, dynamic>>>(stream: GameBackendService.redemptions(), builder: (context, rows) => Column(children: [
                  for (final row in (rows.data ?? []).take(5)) Card(child: ListTile(leading: const Icon(Icons.redeem_rounded, color: _blue), title: Text((row['rewardTitle'] ?? 'Voucher DesaPay').toString()), subtitle: Text((row['status'] ?? 'PENDING').toString() + (row['voucherCode'] == null ? '' : ' • Kode: ${row['voucherCode']}')), trailing: Text('-${row['coinCost'] ?? 0} koin', style: const TextStyle(fontWeight: FontWeight.w700)))),
                  if ((rows.data ?? []).isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Belum ada penukaran koin.', style: TextStyle(color: Colors.black45))),
                ])),
                if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!, style: const TextStyle(color: _blue, fontWeight: FontWeight.w600))),
              ],
            );
          },
        );
      },
    ),
  );

  Future<void> _redeem() async {
    try {
      final result = await GameBackendService.redeem();
      if (mounted) setState(() => _message = 'Permintaan penukaran ${result['rewardTitle']} berhasil dikirim. Menunggu pemrosesan admin.');
      await _refreshCoinWallet();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _claimCheckin() async {
    try {
      final result = await GameBackendService.checkIn();
      final earned = (result['awarded'] as num?)?.toInt() ?? 0;
      if (earned > 0) await _sound.playCoin();
      if (mounted) setState(() => _message = earned == 0
        ? 'Batas koin harianmu (${result['todayEarnedCoins'] ?? 20}/${result['dailyCoinCap'] ?? 20} koin) sudah tercapai! Kembali lagi besok ya.'
        : 'Check-in berhasil: +$earned Koin!');
      await _refreshCoinWallet();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Widget _wallet(int coins) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF0C3C83), Color(0xFF1B82D8)]), borderRadius: BorderRadius.circular(22)),
    child: Row(children: [
      const CircleAvatar(backgroundColor: Colors.white24, child: Icon(Icons.monetization_on_rounded, color: Color(0xFFFFD76A))),
      const SizedBox(width: 12), const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Saldo Koin DesaPay', style: TextStyle(color: Colors.white70)), Text('Koin permainan & reward', style: TextStyle(color: Colors.white60, fontSize: 11))])),
      Text(coins.toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 24)),
    ]),
  );

  Widget _gameCard(Map<String, dynamic> game) {
    final id = (game['id'] ?? '').toString();
    final title = (game['title'] ?? 'Game DesaPay').toString();
    final template = (game['template'] ?? 'desamart').toString();
    final imageUrl = (game['imageUrl'] ?? '').toString();
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(aspectRatio: 4 / 3, child: Stack(fit: StackFit.expand, children: [
          if (_localGameAsset(id) != null)
            Image.asset(_localGameAsset(id)!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => imageUrl.startsWith('https://') ? CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => _art(template)) : _art(template))
          else if (imageUrl.startsWith('https://')) CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => _art(template))
          else _art(template),
          Positioned(left: 12, top: 12, child: _pill('${(game['levelLabel'] ?? 'LEVEL 1').toString()}')),
          Positioned(right: 12, top: 12, child: _pill('+ ${game['rewardPerTap'] ?? 5} koin')),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _navy)),
          const SizedBox(height: 4),
          Text((game['description'] ?? 'Mainkan permainan desa dan kumpulkan Koin DesaPay.').toString(), style: const TextStyle(color: Colors.black54, fontSize: 12)),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busyGame == id ? null : () => _openGame(game),
            icon: const Icon(Icons.play_arrow_rounded), label: Text(_busyGame == id ? 'Memuat...' : 'Main sekarang'),
            style: FilledButton.styleFrom(backgroundColor: _blue, minimumSize: const Size.fromHeight(44)),
          ),
        ])),
      ]),
    );
  }

  Widget _pill(String label) => DecoratedBox(
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .62), borderRadius: BorderRadius.circular(30)),
    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11))),
  );

  Widget _art(String template) {
    final icon = switch (template) {'mancing' => Icons.phishing_rounded, 'lumbung_padi' => Icons.agriculture_rounded, _ => Icons.storefront_rounded};
    final title = switch (template) {'mancing' => 'Mancing di Empang Desa', 'lumbung_padi' => 'Lumbung Padi Desa', _ => 'DesaMart'};
    return Container(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF9BD9E8), Color(0xFF7DBA76), Color(0xFFE7C47B)])),
      child: Stack(children: [
        Positioned(right: -20, bottom: -30, child: Icon(icon, size: 220, color: Colors.white.withValues(alpha: .28))),
        Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 62, color: Colors.white), const SizedBox(height: 8), Text(title, style: const TextStyle(fontSize: 20, color: Colors.white, fontWeight: FontWeight.w900))])),
      ]),
    );
  }

  Future<void> _openGame(Map<String, dynamic> game) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _MiniGamePage(game: game)));
  }

  static const _defaults = [
    {'id':'desamart','title':'DesaMart / Lapak Sayur Keliling','description':'Layani pembeli dan tingkatkan lapak sayur.', 'template':'desamart','rewardPerTap':5,'dailyLimit':100,'enabled':true},
    {'id':'mancing','title':'Mancing di Empang Desa','description':'Lempar kail, tunggu ikan, lalu tarik untuk mendapat koin.', 'template':'mancing','rewardPerTap':5,'dailyLimit':40,'enabled':true},
    {'id':'lumbung_padi','title':'Lumbung Padi Desa','description':'Rawat sawah sampai panen gabah menjadi koin.', 'template':'lumbung_padi','rewardPerTap':5,'dailyLimit':60,'enabled':true},
  ];
}

class _MiniGamePage extends StatefulWidget {
  final Map<String, dynamic> game;
  const _MiniGamePage({required this.game});
  @override
  State<_MiniGamePage> createState() => _MiniGamePageState();
}

class _MiniGamePageState extends State<_MiniGamePage> with TickerProviderStateMixin {
  static const Map<String, String> _nativeGameAssets = {
    'mancing': 'assets/games/mancing_di_kali_desa.png',
    'desamart': 'assets/games/desamart.png',
    'lumbung_padi': 'assets/games/lumbung_padi_desa.png',
  };
  static String? _localGameAsset(String id) => _nativeGameAssets[id];
  final GlobalKey _coinTarget = GlobalKey();
  final _random = math.Random();
  final _sound = DesaPaySoundEngine.instance;
  Timer? _biteTimer;
  bool _ready = false, _busy = false, _shake = false;
  int _progress = 0, _localLevel = 1, _coins = 0, _coinFlight = 0;
  String? _rewardTitle;
  String _floating = '';

  String get _template => (widget.game['template'] ?? 'desamart').toString();
  String get _id => (widget.game['id'] ?? '').toString();
  int get _reward => ((widget.game['rewardPerTap'] as num?)?.toInt() ?? 5).clamp(1, 1000);
  String get _instruction => _template == 'mancing'
      ? (_ready ? 'Ada ikan menyambar! Tarik sekarang!' : 'Lempar kail dan tunggu sambaran ikan.')
      : _template == 'lumbung_padi'
          ? const ['Bibit mulai tumbuh', 'Padi menghijau', 'Bulir mulai menguning', 'Panen raya siap!'][_progress % 4]
          : 'Pembeli datang — layani pesanan di lapakmu.';
  String get _buttonLabel => _template == 'mancing'
      ? (_ready ? 'TARIK!' : 'LEMPAR')
      : _template == 'lumbung_padi'
          ? const ['SIRAM', 'PUPUK', 'RAWAT', 'PANEN!'][_progress % 4]
          : 'LAYANI';

  @override
  void initState() {
    super.initState();
    _loadWallet();
  }

  Future<void> _loadWallet() async {
    try {
      final wallet = await GameBackendService.wallet();
      if (mounted) setState(() => _coins = ((wallet['coinBalance'] ?? wallet['activeCoins'] ?? 0) as num).toInt());
    } catch (error) {
      debugPrint('DesaPay game wallet read failed: $error');
    }
  }

  @override
  void dispose() {
    _biteTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = (widget.game['title'] ?? 'Game DesaPay').toString();
    final sideItems = _template == 'mancing'
        ? const [(Icons.catching_pokemon_rounded, 'Umpan'), (Icons.photo_album_rounded, 'Album')]
        : _template == 'lumbung_padi'
            ? const [(Icons.grass_rounded, 'Pupuk'), (Icons.warehouse_rounded, 'Lumbung')]
            : const [(Icons.inventory_2_rounded, 'Stok'), (Icons.flag_rounded, 'Misi')];
    return Scaffold(
      backgroundColor: const Color(0xFF6D9E83),
      body: Stack(fit: StackFit.expand, children: [
        Positioned.fill(child: MicroScreenShake(active: _shake, child: RepaintBoundary(child: _scene()))),
        const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x55203C4E), Colors.transparent, Color(0xAA102B32)], stops: [0, .38, 1])))),
        const Positioned.fill(child: AmbientSunbeamOverlay()),
        SafeArea(child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          child: Column(children: [
            GameTopHud(name: 'DesaPay', level: _localLevel, xp: _progress % 10, xpMax: 10, coins: _coins, coinKey: _coinTarget, muted: _sound.muted, onSound: () => setState(() => _sound.setMuted(!_sound.muted)), onBack: () => Navigator.of(context).pop()),
            const Spacer(),
            Align(alignment: Alignment.centerLeft, child: GameSideActionRail(items: sideItems)),
            const Spacer(),
            if (_floating.isNotEmpty) Align(alignment: Alignment.center, child: FloatingSpeechBubble(text: _floating)),
            const SizedBox(height: 10),
            Align(alignment: Alignment.center, child: Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black54, blurRadius: 10)]))),
            const SizedBox(height: 4),
            Text(_instruction, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, shadows: [Shadow(color: Colors.black54, blurRadius: 8)])),
            const SizedBox(height: 12),
            GameBottomDock(
              actions: _template == 'mancing'
                  ? const [(Icons.catching_pokemon_rounded, 'Umpan'), (Icons.water_rounded, 'Lempar'), (Icons.menu_book_rounded, 'Album')]
                  : _template == 'lumbung_padi'
                      ? const [(Icons.water_drop_rounded, 'Siram'), (Icons.grass_rounded, 'Pupuk'), (Icons.agriculture_rounded, 'Rawat')]
                      : const [(Icons.shopping_basket_rounded, 'Pesanan'), (Icons.inventory_2_rounded, 'Stok'), (Icons.trending_up_rounded, 'Upgrade')],
              label: _busy ? '...' : _buttonLabel,
              stock: _template == 'mancing' ? 'Umpan x9' : _template == 'lumbung_padi' ? 'Energi 0/3' : 'Stok x9',
              enabled: !_busy,
              onAction: _tap,
            ),
            const SizedBox(height: 8),
          ]),
        )),
        if (_rewardTitle != null) Positioned.fill(child: GestureDetector(
          onTap: () => setState(() => _rewardTitle = null),
          child: Container(color: Colors.black45, alignment: Alignment.center, child: FoilRewardCard(title: _rewardTitle!, subtitle: 'Reward berhasil didapat', legendary: _rewardTitle!.contains('Legendaris'))),
        )),
        Positioned.fill(child: FlyingCoinOverlay(trigger: _coinFlight, target: _coinTarget)),
      ]),
    );
  }

  Widget _scene() {
    final asset = _localGameAsset(_id);
    final cleanAsset = switch (_id) { 'desamart' => 'assets/games/desamart_bg_clean.png', 'mancing' => 'assets/games/mancing_di_kali_desa_bg_clean.png', 'lumbung_padi' => 'assets/games/lumbung_padi_desa_bg_clean.png', _ => null };
    final imageUrl = (widget.game['imageUrl'] ?? '').toString();
    if (asset != null) return Stack(fit: StackFit.expand, children: [
      if (cleanAsset != null) Image.asset(cleanAsset, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Image.asset(asset, fit: BoxFit.cover, errorBuilder: (_, __, ___) => imageUrl.startsWith('https://') ? CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => _fallbackScene()) : _fallbackScene())),
      Container(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withValues(alpha: .08), Colors.transparent, Colors.black.withValues(alpha: .18)]))),
      Positioned(left: 0, right: 0, bottom: 0, child: LivingFloat(phase: .7, amplitude: 5, child: Icon(_template == 'mancing' ? Icons.waves_rounded : _template == 'lumbung_padi' ? Icons.grass_rounded : Icons.storefront_rounded, color: Colors.white.withValues(alpha: .12), size: 120))),
    ]);
    if (imageUrl.startsWith('https://')) return CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => _fallbackScene());
    return _fallbackScene();
  }

  Widget _fallbackScene() => Container(
    decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF9BDDEB), Color(0xFF84BD77), Color(0xFFE4C27A)])),
    child: Center(child: LivingFloat(child: Icon(switch (_template) {'mancing' => Icons.phishing_rounded, 'lumbung_padi' => Icons.agriculture_rounded, _ => Icons.storefront_rounded}, size: 150, color: Colors.white.withValues(alpha: .7)))),
  );

  Future<void> _tap() async {
    if (_busy) return;
    if (_template == 'mancing' && !_ready) {
      await _sound.playSplash();
      setState(() => _floating = '🎣 Pelampung mulai bergerak...');
      _biteTimer?.cancel();
      _biteTimer = Timer(Duration(seconds: 2 + _random.nextInt(4)), () {
        if (mounted) setState(() { _ready = true; _floating = '❗ IKAN MENYAMBAR — TARIK!'; });
      });
      return;
    }
    if (_template == 'mancing') _biteTimer?.cancel();
    setState(() { _busy = true; _floating = ''; _rewardTitle = null; });
    try {
      final response = await GameBackendService.award(_id, _reward);
      final earned = (response['awarded'] as num?)?.toInt() ?? 0;
      if (earned <= 0) {
        if (mounted) _showFriendlyError('Batas koin hari ini sudah tercapai. Coba lagi besok ya.');
        return;
      }
      if (_template == 'mancing') {
        final fish = (response['fish'] ?? 'Ikan Desa').toString();
        await _sound.playCatch(rare: fish == 'Ikan Mas Legendaris');
        if (mounted) setState(() => _rewardTitle = fish);
      } else if (_template == 'lumbung_padi') {
        if (_progress % 4 == 3) {
          await _sound.playHarvest();
          if (mounted) setState(() => _rewardTitle = 'Panen Emas');
        } else {
          await _sound.playWaterDrop();
        }
      } else {
        await _sound.playCashRegister();
        if (mounted) setState(() => _rewardTitle = 'Bonus DesaMart');
      }
      await _sound.playCoin();
      if (mounted) setState(() {
        _progress++;
        _localLevel = 1 + _progress ~/ 10;
        _coins += earned;
        _coinFlight++;
        _ready = false;
        _floating = '+$earned Koin';
        _shake = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 190));
      if (mounted) setState(() => _shake = false);
    } catch (error) {
      debugPrint('DesaPay game action failed ($_id): $error');
      if (mounted) _showFriendlyError('Aksi belum berhasil. Periksa koneksi lalu coba lagi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showFriendlyError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF263B4D),
        duration: const Duration(seconds: 3),
        content: Text(message, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        action: SnackBarAction(label: 'Coba Lagi', textColor: const Color(0xFFFFD36B), onPressed: _tap),
      ));
  }
}
