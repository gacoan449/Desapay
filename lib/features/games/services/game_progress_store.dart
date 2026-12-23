import 'package:shared_preferences/shared_preferences.dart';

/// Tracks local arena XP, daily check-in streak, and daily mission progress
/// so the hub feels like a live super-app game center.
///
/// Server-side DesaPay coin balances remain strictly validated by
/// `GameBackendService` and are never modified here.
class GameMission {
  const GameMission({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.target,
    required this.xpReward,
    required this.claimed,
  });

  final String id;
  final String title;
  final String subtitle;
  final int progress;
  final int target;
  final int xpReward;
  final bool claimed;

  bool get completed => progress >= target;
  bool get claimable => completed && !claimed;
  double get ratio => (progress / target).clamp(0.0, 1.0);
}

class GameHubSnapshot {
  const GameHubSnapshot({
    required this.streakDay,
    required this.checkedInToday,
    required this.arenaXp,
    required this.missions,
  });

  final int streakDay; // 1..7
  final bool checkedInToday;
  final int arenaXp;
  final List<GameMission> missions;

  int get claimableCount => missions.where((m) => m.claimable).length;
}

class GameProgressStore {
  GameProgressStore._();
  static final GameProgressStore instance = GameProgressStore._();

  static const _prefix = 'desapay_hub_';

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  String _yesterdayKey() {
    final y = DateTime.now().subtract(const Duration(days: 1));
    return '${y.year}-${y.month.toString().padLeft(2, '0')}-${y.day.toString().padLeft(2, '0')}';
  }

  Future<GameHubSnapshot> load() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _todayKey();

    if (prefs.getString('${_prefix}day') != today) {
      await prefs.setString('${_prefix}day', today);
      await prefs.setInt('${_prefix}m_checkin', 0);
      await prefs.setInt('${_prefix}m_play', 0);
      await prefs.setInt('${_prefix}m_fish', 0);
      await prefs.setInt('${_prefix}m_harvest', 0);
      await prefs.setInt('${_prefix}m_serve', 0);
      await prefs.setStringList('${_prefix}claimed', const []);
    }

    final lastCheckIn = prefs.getString('${_prefix}last_checkin') ?? '';
    final checkedInToday = lastCheckIn == today;
    final rawStreak = prefs.getInt('${_prefix}streak') ?? 1;
    final streakDay = checkedInToday || lastCheckIn == _yesterdayKey()
        ? rawStreak.clamp(1, 7)
        : 1;
    final claimed = (prefs.getStringList('${_prefix}claimed') ?? const []).toSet();
    final arenaXp = prefs.getInt('${_prefix}arena_xp') ?? 0;

    final missions = [
      GameMission(
        id: 'checkin',
        title: 'Check-in Harian',
        subtitle: 'Klaim absen hari ini di DesaPay',
        progress: prefs.getInt('${_prefix}m_checkin') ?? 0,
        target: 1,
        xpReward: 15,
        claimed: claimed.contains('checkin'),
      ),
      GameMission(
        id: 'play',
        title: 'Mainkan Mini-Game',
        subtitle: 'Buka & mainkan 1 permainan desa',
        progress: prefs.getInt('${_prefix}m_play') ?? 0,
        target: 1,
        xpReward: 20,
        claimed: claimed.contains('play'),
      ),
      GameMission(
        id: 'fish',
        title: 'Strike di Kali Desa',
        subtitle: 'Tangkap 2 ikan segar',
        progress: prefs.getInt('${_prefix}m_fish') ?? 0,
        target: 2,
        xpReward: 30,
        claimed: claimed.contains('fish'),
      ),
      GameMission(
        id: 'harvest',
        title: 'Panen Lumbung Padi',
        subtitle: 'Selesaikan 1 kali panen gabah',
        progress: prefs.getInt('${_prefix}m_harvest') ?? 0,
        target: 1,
        xpReward: 30,
        claimed: claimed.contains('harvest'),
      ),
      GameMission(
        id: 'serve',
        title: 'Kasir Andal DesaMart',
        subtitle: 'Layani 3 pembeli lapak sayur',
        progress: prefs.getInt('${_prefix}m_serve') ?? 0,
        target: 3,
        xpReward: 35,
        claimed: claimed.contains('serve'),
      ),
    ];

    return GameHubSnapshot(
      streakDay: streakDay,
      checkedInToday: checkedInToday,
      arenaXp: arenaXp,
      missions: missions,
    );
  }

  Future<void> recordCheckIn() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _todayKey();
    final last = prefs.getString('${_prefix}last_checkin') ?? '';
    if (last != today) {
      final prev = prefs.getInt('${_prefix}streak') ?? 0;
      final nextStreak = last == _yesterdayKey() ? (prev % 7) + 1 : 1;
      await prefs.setInt('${_prefix}streak', nextStreak);
      await prefs.setString('${_prefix}last_checkin', today);
    }
    await _ensureToday(prefs, today);
    await prefs.setInt('${_prefix}m_checkin', 1);
  }

  Future<void> incrementMission(String id, {int by = 1}) async {
    final prefs = await SharedPreferences.getInstance();
    await _ensureToday(prefs, _todayKey());
    final key = '${_prefix}m_$id';
    final current = prefs.getInt(key) ?? 0;
    await prefs.setInt(key, current + by);
    await prefs.setInt('${_prefix}arena_xp', (prefs.getInt('${_prefix}arena_xp') ?? 0) + by * 5);
  }

  Future<int> claimMission(String id, int xpReward) async {
    final prefs = await SharedPreferences.getInstance();
    await _ensureToday(prefs, _todayKey());
    final claimed = (prefs.getStringList('${_prefix}claimed') ?? const []).toSet();
    if (claimed.contains(id)) return 0;
    claimed.add(id);
    await prefs.setStringList('${_prefix}claimed', claimed.toList());
    final newXp = (prefs.getInt('${_prefix}arena_xp') ?? 0) + xpReward;
    await prefs.setInt('${_prefix}arena_xp', newXp);
    return xpReward;
  }

  Future<void> _ensureToday(SharedPreferences prefs, String today) async {
    if (prefs.getString('${_prefix}day') != today) {
      await prefs.setString('${_prefix}day', today);
      await prefs.setInt('${_prefix}m_checkin', 0);
      await prefs.setInt('${_prefix}m_play', 0);
      await prefs.setInt('${_prefix}m_fish', 0);
      await prefs.setInt('${_prefix}m_harvest', 0);
      await prefs.setInt('${_prefix}m_serve', 0);
      await prefs.setStringList('${_prefix}claimed', const []);
    }
  }
}
