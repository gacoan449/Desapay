import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/audio/desapay_sound_engine.dart';
import 'services/game_backend_service.dart';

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
  late final AnimationController _bounce = AnimationController(vsync: this, duration: const Duration(milliseconds: 180), lowerBound: .92, upperBound: 1)..value = 1;
  Timer? _biteTimer;
  bool _ready = false;
  bool _busy = false;
  int _progress = 0;
  int _localLevel = 1;
  String _floating = '';
  final _random = math.Random();
  final _sound = DesaPaySoundEngine.instance;

  String get _template => (widget.game['template'] ?? 'desamart').toString();
  String get _id => (widget.game['id'] ?? '').toString();
  int get _reward => ((widget.game['rewardPerTap'] as num?)?.toInt() ?? 5).clamp(1, 1000);

  @override
  void dispose() { _biteTimer?.cancel(); _bounce.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final title = (widget.game['title'] ?? 'Mini Game').toString();
    return Scaffold(
      appBar: AppBar(title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis), actions: [IconButton(onPressed: () => setState(() => _sound.setMuted(!_sound.muted)), icon: Icon(_sound.muted ? Icons.volume_off : Icons.volume_up))]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AspectRatio(aspectRatio: 4 / 3, child: GestureDetector(
          onTap: _tap,
          child: AnimatedBuilder(animation: _bounce, builder: (_, child) => Transform.scale(scale: _bounce.value, child: child),
            child: Stack(fit: StackFit.expand, children: [
              _scene(),
              if (_floating.isNotEmpty) Align(alignment: Alignment.center, child: Text(_floating, style: const TextStyle(color: Color(0xFFFFE36D), fontSize: 28, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black54, blurRadius: 6)]))),
              Positioned(left: 12, bottom: 12, child: _pill('LEVEL $_localLevel')),
            ]),
          ),
        )),
        const SizedBox(height: 14),
        LinearProgressIndicator(value: (_progress % 10) / 10, minHeight: 9, borderRadius: BorderRadius.circular(20)),
        const SizedBox(height: 10),
        Text(_instruction, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, color: _navy)),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: _busy ? null : _tap, icon: const Icon(Icons.touch_app_rounded), label: Text(_buttonLabel), style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: _blue)),
      ]),
    );
  }

  String get _instruction => _template == 'mancing' ? (_ready ? 'Ada ikan! Tarik kail sekarang!' : 'Lempar kail, tunggu sampai ikan menyambar.') : _template == 'lumbung_padi' ? const ['Siram bibit sawah','Beri nutrisi agar padi tumbuh','Tunggu padi menguning','Panen gabah dan dapatkan koin'][_progress % 4] : 'Tap untuk melayani pembeli dan mengembangkan lapak.';
  String get _buttonLabel => _template == 'mancing' ? (_ready ? 'TARIK KAIL!' : 'LEMPAR KAIL') : _template == 'lumbung_padi' ? (['SIRAM','PUPUK','RAWAT','PANEN'][_progress % 4]) : 'LAYANI PEMBELI';

  Widget _scene() {
    final asset = _localGameAsset(_id);
    final imageUrl = (widget.game['imageUrl'] ?? '').toString();
    if (asset != null) return Image.asset(asset, fit: BoxFit.cover, errorBuilder: (_, __, ___) => imageUrl.startsWith('https://') ? CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => _fallbackScene()) : _fallbackScene());
    if (imageUrl.startsWith('https://')) return CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => _fallbackScene());
    return _fallbackScene();
  }
  Widget _fallbackScene() => Container(
    decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8CD5E9), Color(0xFF80BD70), Color(0xFFB88A52)])),
    child: Center(child: Icon(switch (_template) {'mancing' => Icons.phishing_rounded, 'lumbung_padi' => Icons.agriculture_rounded, _ => Icons.storefront_rounded}, size: 130, color: Colors.white)),
  );
  Widget _pill(String value) => Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: _navy.withValues(alpha: .75), borderRadius: BorderRadius.circular(12)), child: Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)));

  Future<void> _tap() async {
    if (_busy) return;
    _bounce.forward(from: .92);
    if (_template == 'mancing' && !_ready) {
      await _sound.playSplash();
      setState(() { _ready = false; _floating = '🎣'; });
      _biteTimer?.cancel();
      _biteTimer = Timer(Duration(seconds: 2 + _random.nextInt(4)), () {
        if (mounted) setState(() { _ready = true; _floating = '🐟!'; });
      });
      return;
    }
    if (_template == 'mancing' && !_ready) return;
    if (_template == 'mancing') _biteTimer?.cancel();
    setState(() { _busy = true; _floating = '+Koin'; });
    try {
      final response = await GameBackendService.award(_id, _reward);
      final earned = (response['awarded'] as num?)?.toInt() ?? 0;
      if (earned == 0) {
        if (mounted) setState(() => _floating = 'Batas koin harianmu (${response['todayEarnedCoins'] ?? 20}/${response['dailyCoinCap'] ?? 20} koin) sudah tercapai! Kembali lagi besok ya.');
        return;
      }
      if (_template == 'mancing') {
        final fish = (response['fish'] ?? 'Lele').toString();
        await _sound.playCatch(rare: fish == 'Ikan Mas Legendaris');
        if (mounted) setState(() => _floating = '$fish +$earned');
      } else if (_template == 'lumbung_padi') {
        if (_progress % 4 == 3) await _sound.playHarvest(); else await _sound.playWaterDrop();
      } else { await _sound.playCashRegister(); }
      await _sound.playCoin();
      if (mounted) setState(() { _progress++; _localLevel = 1 + _progress ~/ 10; _ready = false; _floating = '+$earned Koin'; });
    } catch (error) {
      if (mounted) setState(() => _floating = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
