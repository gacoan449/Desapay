import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/audio/desapay_sound_engine.dart';
import '../../core/errors/user_facing_error.dart';
import 'mini_game_page.dart';
import 'services/game_backend_service.dart';
import 'services/game_progress_store.dart';
import 'widgets/corporate_game_hub_widgets.dart';
import 'widgets/living_game_widgets.dart';

const _navy = Color(0xFF10243D);
const _blue = Color(0xFF1769D2);
const _deepBlue = Color(0xFF0A3A7A);
const _gold = Color(0xFFFFD36B);
const _bg = Color(0xFFF3F6FB);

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

  final _sound = DesaPaySoundEngine.instance;
  final _progressStore = GameProgressStore.instance;
  String? _busyGame;
  bool _actionBusy = false;
  DateTime? _nextExpiry;
  int? _activeCoins;
  int _coinBalance = 0;
  GameHubSnapshot? _hub;

  @override
  void initState() {
    super.initState();
    _refreshCoinWallet();
    _loadHub();
  }

  Future<void> _loadHub() async {
    try {
      final snap = await _progressStore.load();
      if (mounted) setState(() => _hub = snap);
    } catch (_) {}
  }

  Future<void> _claimMission(GameMission mission) async {
    if (!mission.claimable) return;
    HapticFeedback.mediumImpact();
    final reward = await _progressStore.claimMission(mission.id, mission.xpReward);
    if (reward > 0) {
      await _sound.playMissionClaim();
      _showToast('Misi selesai! +$reward XP Arena ditambahkan.');
    }
    await _loadHub();
  }

  Future<void> _refreshCoinWallet() async {
    try {
      final result = await GameBackendService.wallet();
      if (!mounted) return;
      setState(() {
        _coinBalance = (result['coinBalance'] as num?)?.toInt() ?? 0;
        _activeCoins = (result['activeCoins'] as num?)?.toInt() ?? _coinBalance;
        final raw = result['nextExpiry'];
        _nextExpiry = raw is num
            ? DateTime.fromMillisecondsSinceEpoch(raw.toInt())
            : raw is String
                ? DateTime.tryParse(raw)
                : null;
      });
    } catch (_) {}
  }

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

  void _showToast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          backgroundColor: isError ? const Color(0xFFB3261E) : _navy,
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline_rounded : Icons.check_circle_rounded,
                color: isError ? Colors.white : _gold,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          elevation: 0,
          scrolledUnderElevation: 1,
          backgroundColor: _blue,
          foregroundColor: Colors.white,
          centerTitle: true,
          title: const Column(
            children: [
              Text(
                'Game DesaPay',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              Text(
                'Main seru, kumpulkan koin & reward',
                style: TextStyle(fontSize: 11, color: Colors.white70, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: _sound.muted ? 'Aktifkan suara' : 'Matikan suara',
              onPressed: () => setState(() => _sound.setMuted(!_sound.muted)),
              icon: Icon(_sound.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: StreamBuilder<List<Map<String, dynamic>>>(
          stream: GameBackendService.games(),
          builder: (context, snapshot) {
            final games = _composeGames(snapshot.data ?? const []);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                  children: [
                    StaggeredEntrance(index: 0, child: _wallet(_coinBalance)),
                    const SizedBox(height: 12),
                    StaggeredEntrance(index: 1, child: _quickActions()),
                    if (_hub != null) ...[
                      const SizedBox(height: 14),
                      StaggeredEntrance(
                        index: 2,
                        child: DailyStreakStrip(
                          streakDay: _hub!.streakDay,
                          checkedInToday: _hub!.checkedInToday,
                          busy: _actionBusy,
                          onCheckIn: _claimCheckin,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Pilih permainan',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: _navy,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: _blue.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${games.length} game aktif',
                            style: const TextStyle(
                              color: _blue,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    for (var i = 0; i < games.length; i++)
                      StaggeredEntrance(
                        index: i + 3,
                        child: _gameCard(games[i]),
                      ),
                    if (_hub != null) ...[
                      const SizedBox(height: 8),
                      StaggeredEntrance(
                        index: 4,
                        child: DailyMissionsCard(
                          missions: _hub!.missions,
                          onClaim: _claimMission,
                        ),
                      ),
                      const SizedBox(height: 16),
                      StaggeredEntrance(
                        index: 5,
                        child: VillageLeaderboardCard(
                          userXp: _hub!.arenaXp,
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],
                    const SizedBox(height: 4),
                    const Row(
                      children: [
                        Icon(Icons.history_rounded, color: _navy, size: 19),
                        SizedBox(width: 6),
                        Text(
                          'Riwayat penukaran',
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: _navy),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _redemptionHistory(),
                  ],
                );
          },
        ),
      );

  Future<void> _redeem() async {
    if (_actionBusy) return;
    HapticFeedback.lightImpact();
    setState(() => _actionBusy = true);
    try {
      final vouchers = await GameBackendService.voucherCatalog();
      if (!mounted) return;
      if (vouchers.isEmpty) {
        _showToast('Belum ada voucher yang tersedia untuk ditukar.', isError: true);
        return;
      }
      final selected = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => SafeArea(
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tukar Koin ke Voucher', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _navy)),
                const SizedBox(height: 6),
                const Text('Koin dipotong langsung dan permintaan masuk ke antrean admin.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                const SizedBox(height: 12),
                for (final voucher in vouchers)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(backgroundColor: Color(0xFFE8F2FF), child: Icon(Icons.redeem_rounded, color: _blue)),
                    title: Text((voucher['title'] ?? 'Voucher DesaPay').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text((voucher['description'] ?? '').toString()),
                    trailing: Text('${voucher['coin_cost']} koin', style: const TextStyle(fontWeight: FontWeight.w900, color: _blue)),
                    onTap: () => Navigator.pop(sheetContext, voucher),
                  ),
              ],
            ),
          ),
        ),
      );
      if (selected == null || !mounted) return;
      final cost = (selected['coin_cost'] as num?)?.toInt() ?? 0;
      if (_coinBalance < cost) {
        _showToast('Koin belum cukup untuk voucher ini.', isError: true);
        return;
      }
      final result = await GameBackendService.redeem((selected['voucher_id'] ?? '').toString());
      _showToast('Permintaan ${selected['title']} masuk antrean admin. Sisa koin: ${result['balance'] ?? _coinBalance}.');
      await _refreshCoinWallet();
      if (mounted) setState(() {});
    } catch (error) {
      _showToast(UserFacingError.message(error, fallback: 'Permintaan belum dapat diproses. Silakan coba lagi.'), isError: true);
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _claimCheckin() async {
    if (_actionBusy) return;
    HapticFeedback.lightImpact();
    setState(() => _actionBusy = true);
    try {
      final result = await GameBackendService.checkIn();
      final earned = (result['awarded'] as num?)?.toInt() ?? 0;
      if (earned > 0) await _sound.playCoin();
      await _progressStore.recordCheckIn();
      await _loadHub();
      _showToast(
        earned == 0
            ? 'Batas koin harianmu (${result['todayEarnedCoins'] ?? 20}/${result['dailyCoinCap'] ?? 20} koin) sudah tercapai! Kembali lagi besok ya.'
            : 'Check-in berhasil: +$earned Koin!',
      );
      await _refreshCoinWallet();
    } catch (error) {
      _showToast(error.toString().replaceFirst('Bad state: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Widget _wallet(int coins) => ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: ShimmerSweep(
          opacity: 0.16,
          duration: const Duration(milliseconds: 4200),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_deepBlue, _blue, Color(0xFF1F8BE3)],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: const [
                BoxShadow(color: Color(0x381769D2), blurRadius: 20, offset: Offset(0, 10)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    LivingFloat(
                      amplitude: 2.5,
                      duration: const Duration(seconds: 3),
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.18),
                          border: Border.all(color: _gold.withValues(alpha: 0.8), width: 1.8),
                        ),
                        child: const Icon(Icons.monetization_on_rounded, color: _gold, size: 28),
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Saldo Koin DesaPay',
                            style: TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Koin permainan & reward harian',
                            style: TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    AnimatedCoinCounter(
                      value: coins,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 30,
                        letterSpacing: -0.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                if (_nextExpiry != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Koin aktif: ${_activeCoins ?? coins} • Hangus terdekat: ${_nextExpiry!.toLocal().day.toString().padLeft(2, '0')}/${_nextExpiry!.toLocal().month.toString().padLeft(2, '0')}/${_nextExpiry!.toLocal().year}',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );

  Widget _quickActions() => Row(
        children: [
          Expanded(
            child: _quickActionTile(
              icon: Icons.calendar_today_rounded,
              iconBg: const Color(0xFFFFF4DC),
              iconColor: const Color(0xFFE08B00),
              title: 'Check-in Harian',
              subtitle: 'Klaim koin gratis',
              onTap: _actionBusy ? null : _claimCheckin,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _quickActionTile(
              icon: Icons.redeem_rounded,
              iconBg: const Color(0xFFE8F2FF),
              iconColor: _blue,
              title: 'Tukar Koin',
              subtitle: 'Voucher & hadiah',
              onTap: _actionBusy ? null : _redeem,
            ),
          ),
        ],
      );

  Widget _quickActionTile({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) =>
      BouncyGameButton(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE5ECF5)),
            boxShadow: const [
              BoxShadow(color: Color(0x0D10243D), blurRadius: 12, offset: Offset(0, 4)),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: iconColor, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _navy, fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.black54, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _gameCard(Map<String, dynamic> game) {
    final id = (game['id'] ?? '').toString();
    final title = (game['title'] ?? 'Game DesaPay').toString();
    final template = (game['template'] ?? 'desamart').toString();
    final imageUrl = (game['imageUrl'] ?? '').toString();

    return BouncyGameButton(
      onTap: _busyGame == id ? null : () => _openGame(game),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFE6EDF6)),
          boxShadow: const [
            BoxShadow(color: Color(0x1210243D), blurRadius: 18, offset: Offset(0, 8)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  KenBurnsBackdrop(
                    scaleDelta: 0.045,
                    panOffset: 6,
                    duration: const Duration(seconds: 20),
                    child: _localGameAsset(id) != null
                        ? Image.asset(
                            _localGameAsset(id)!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => imageUrl.startsWith('https://')
                                ? CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => _art(template))
                                : _art(template),
                          )
                        : imageUrl.startsWith('https://')
                            ? CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => _art(template))
                            : _art(template),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x33000000), Colors.transparent, Color(0x660A1E33)],
                        stops: [0.0, 0.45, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 12,
                    top: 12,
                    child: _pill((game['levelLabel'] ?? 'LEVEL 1').toString()),
                  ),
                  Positioned(
                    right: 12,
                    top: 12,
                    child: _rewardPill('+${game['rewardPerTap'] ?? 5} koin'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: _navy),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (game['description'] ?? 'Mainkan permainan desa dan kumpulkan Koin DesaPay.').toString(),
                    style: const TextStyle(color: Colors.black54, fontSize: 12.5, height: 1.35),
                  ),
                  const SizedBox(height: 14),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [_blue, Color(0xFF1F8BE3)]),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [
                        BoxShadow(color: Color(0x401769D2), blurRadius: 12, offset: Offset(0, 5)),
                      ],
                    ),
                    child: SizedBox(
                      height: 44,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _busyGame == id ? Icons.hourglass_top_rounded : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 21,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _busyGame == id ? 'Memuat...' : 'Main sekarang',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(String label) => DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xB310243D),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            label,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 10.5),
          ),
        ),
      );

  Widget _rewardPill(String label) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFFFE082), Color(0xFFFFB300)]),
          borderRadius: BorderRadius.circular(30),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.monetization_on_rounded, color: _navy, size: 13),
              const SizedBox(width: 3),
              Text(
                label,
                style: const TextStyle(color: _navy, fontWeight: FontWeight.w900, fontSize: 10.5),
              ),
            ],
          ),
        ),
      );

  Widget _redemptionHistory() => StreamBuilder<List<Map<String, dynamic>>>(
        stream: GameBackendService.redemptions(),
        builder: (context, rows) {
          final items = (rows.data ?? const []).take(5).toList();
          if (items.isEmpty) {
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE6EDF6)),
              ),
              child: const Column(
                children: [
                  Icon(Icons.card_giftcard_rounded, color: Colors.black26, size: 34),
                  SizedBox(height: 6),
                  Text(
                    'Belum ada penukaran koin',
                    style: TextStyle(color: _navy, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Mainkan game & kumpulkan koin untuk ditukar voucher.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black45, fontSize: 11.5),
                  ),
                ],
              ),
            );
          }
          return Column(
            children: [
              for (final row in items) _redemptionTile(row),
            ],
          );
        },
      );

  Widget _redemptionTile(Map<String, dynamic> row) {
    final status = (row['status'] ?? 'PENDING').toString().toUpperCase();
    final (badgeBg, badgeFg) = switch (status) {
      'APPROVED' || 'FULFILLED' || 'SELESAI' || 'SUCCESS' => (const Color(0xFFE6F6EC), const Color(0xFF1A7F37)),
      'REJECTED' || 'CANCELLED' || 'DITOLAK' || 'FAILED' => (const Color(0xFFFDECEC), const Color(0xFFB3261E)),
      _ => (const Color(0xFFFFF4DC), const Color(0xFF9A6700)),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE6EDF6)),
      ),
      child: ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFFEAF2FD),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.redeem_rounded, color: _blue, size: 20),
        ),
        title: Text(
          (row['voucher_title'] ?? row['rewardTitle'] ?? 'Voucher DesaPay').toString(),
          style: const TextStyle(fontWeight: FontWeight.w800, color: _navy, fontSize: 13.5),
        ),
        subtitle: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(8)),
              child: Text(
                status,
                style: TextStyle(color: badgeFg, fontSize: 10, fontWeight: FontWeight.w800),
              ),
            ),
            if ((row['voucher_code'] ?? row['voucherCode']) != null)
              Text(
                'Kode: ${row['voucher_code'] ?? row['voucherCode']}',
                style: const TextStyle(fontSize: 11, color: Colors.black54, fontWeight: FontWeight.w600),
              ),
          ],
        ),
        trailing: Text(
          '-${row['coin_cost'] ?? row['coinCost'] ?? 0} koin',
          style: const TextStyle(fontWeight: FontWeight.w900, color: _navy, fontSize: 12.5),
        ),
      ),
    );
  }

  Widget _art(String template) {
    final icon = switch (template) {
      'mancing' => Icons.phishing_rounded,
      'lumbung_padi' => Icons.agriculture_rounded,
      _ => Icons.storefront_rounded,
    };
    final title = switch (template) {
      'mancing' => 'Mancing di Kali Desa',
      'lumbung_padi' => 'Lumbung Padi Desa',
      _ => 'DesaMart',
    };
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9BD9E8), Color(0xFF7DBA76), Color(0xFFE7C47B)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -20,
            bottom: -30,
            child: Icon(icon, size: 220, color: Colors.white.withValues(alpha: .28)),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 62, color: Colors.white),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(fontSize: 20, color: Colors.white, fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openGame(Map<String, dynamic> game) async {
    HapticFeedback.lightImpact();
    _sound.playTap();
    await _progressStore.incrementMission('play');
    if (!mounted) return;
    setState(() => _busyGame = (game['id'] ?? '').toString());
    try {
      await Navigator.of(context).push(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 300),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (_, anim, __) => FadeTransition(
            opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
            child: MiniGamePage(game: game),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busyGame = null);
        _refreshCoinWallet();
        _loadHub();
      }
    }
  }

  static const _defaults = [
    {
      'id': 'desamart',
      'title': 'DesaMart',
      'description': 'Layani pembeli dan kembangkan lapak sayur.',
      'template': 'desamart',
      'rewardPerTap': 5,
      'dailyLimit': 100,
      'enabled': true,
    },
    {
      'id': 'mancing',
      'title': 'Mancing di Kali Desa',
      'description': 'Lempar kail, tunggu sambaran, dan tarik ikan.',
      'template': 'mancing',
      'rewardPerTap': 5,
      'dailyLimit': 40,
      'enabled': true,
    },
    {
      'id': 'lumbung_padi',
      'title': 'Lumbung Padi Desa',
      'description': 'Rawat sawah sampai panen gabah menjadi koin.',
      'template': 'lumbung_padi',
      'rewardPerTap': 5,
      'dailyLimit': 60,
      'enabled': true,
    },
  ];
}
