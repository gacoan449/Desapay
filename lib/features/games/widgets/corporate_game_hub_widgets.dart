import 'package:flutter/material.dart';

import '../../../config/app_tokens.dart';
import '../services/game_progress_store.dart';
import 'living_game_widgets.dart';

const _navy = Color(0xFF0E2340);
const _blue = Color(0xFF1769D2);
const _royal = Color(0xFF0C4BA3);
const _gold = Color(0xFFFFD36B);
const _amber = Color(0xFFFF9F1C);

/// Glossy 7-day check-in streak strip inspired by Shopee Coins & GoPay.
class DailyStreakStrip extends StatelessWidget {
  const DailyStreakStrip({
    super.key,
    required this.streakDay,
    required this.checkedInToday,
    required this.onCheckIn,
    this.busy = false,
  });

  final int streakDay;
  final bool checkedInToday;
  final VoidCallback onCheckIn;
  final bool busy;

  static const _dayRewards = ['+XP', '+XP', '+XP', '+XP', '+XP', '+XP', 'BONUS'];

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(tokens.radiusCard + 2),
        border: Border.all(color: tokens.border.withValues(alpha: 0.7)),
        boxShadow: tokens.shadowCard,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  gradient: tokens.goldAccentGradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.local_fire_department_rounded, color: _navy, size: 17),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Check-in Beruntun 7 Hari',
                      style: TextStyle(color: tokens.textMain, fontWeight: FontWeight.w900, fontSize: 13.5),
                    ),
                    Text(
                      checkedInToday
                          ? 'Hari ke-$streakDay aktif! Kembali besok ya.'
                          : 'Klaim hari ke-$streakDay untuk lanjutkan streak!',
                      style: TextStyle(color: tokens.textSub, fontSize: 11),
                    ),
                  ],
                ),
              ),
              BouncyGameButton(
                onTap: busy ? null : onCheckIn,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: checkedInToday
                        ? const LinearGradient(colors: [Color(0xFFE6F6EC), Color(0xFFD1F0DC)])
                        : tokens.promoWarmGradient,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: checkedInToday
                        ? null
                        : [BoxShadow(color: _amber.withValues(alpha: 0.34), blurRadius: 10, offset: const Offset(0, 4))],
                  ),
                  child: Text(
                    checkedInToday ? 'Selesai ✓' : 'Klaim',
                    style: TextStyle(
                      color: checkedInToday ? const Color(0xFF1A7F37) : Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var day = 1; day <= 7; day++) _dayCell(day),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayCell(int day) {
    final done = checkedInToday ? day <= streakDay : day < streakDay;
    final active = !checkedInToday && day == streakDay;
    final isBonus = day == 7;

    return Expanded(
      child: Container(
        margin: EdgeInsets.only(right: day == 7 ? 0 : 4),
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          gradient: done
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFF3C4), Color(0xFFFFD36B)],
                )
              : active
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [_blue, Color(0xFF1F8BE3)],
                    )
                  : null,
          color: done || active ? null : const Color(0xFFF3F6FB),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: done
                ? const Color(0xFFF5A623)
                : active
                    ? _blue
                    : const Color(0xFFE1E9F4),
            width: active ? 1.6 : 1,
          ),
          boxShadow: active
              ? const [BoxShadow(color: Color(0x331769D2), blurRadius: 8, offset: Offset(0, 3))]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              done
                  ? Icons.check_circle_rounded
                  : isBonus
                      ? Icons.workspace_premium_rounded
                      : Icons.monetization_on_rounded,
              size: 16,
              color: done
                  ? const Color(0xFF9A5B00)
                  : active
                      ? _gold
                      : (isBonus ? _amber : Colors.black26),
            ),
            const SizedBox(height: 3),
            Text(
              'H$day',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
                color: active ? Colors.white : _navy,
              ),
            ),
            Text(
              _dayRewards[day - 1],
              style: TextStyle(
                fontSize: 7.5,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white70 : Colors.black45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Glossy Shopee/GoPay-style Daily Missions card with live progress bars.
class DailyMissionsCard extends StatelessWidget {
  const DailyMissionsCard({
    super.key,
    required this.missions,
    required this.onClaim,
  });

  final List<GameMission> missions;
  final ValueChanged<GameMission> onClaim;

  @override
  Widget build(BuildContext context) {
    final completed = missions.where((m) => m.completed).length;
    final claimable = missions.where((m) => m.claimable).length;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE3ECF7)),
        boxShadow: const [
          BoxShadow(color: Color(0x1410243D), blurRadius: 18, offset: Offset(0, 7)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_royal, _blue, Color(0xFF1F90EA)],
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(Icons.task_alt_rounded, color: _gold, size: 19),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Misi Harian Arena',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14.5),
                      ),
                      Text(
                        'Selesaikan misi untuk naik level & XP Arena',
                        style: TextStyle(color: Colors.white70, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: claimable > 0 ? _gold : Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    claimable > 0 ? '$claimable siap klaim!' : '$completed/${missions.length}',
                    style: TextStyle(
                      color: claimable > 0 ? _navy : Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < missions.length; i++) ...[
            _missionRow(missions[i]),
            if (i < missions.length - 1)
              const Divider(height: 1, indent: 16, endIndent: 16, color: Color(0xFFF0F4FA)),
          ],
        ],
      ),
    );
  }

  Widget _missionRow(GameMission mission) {
    final icon = switch (mission.id) {
      'checkin' => Icons.calendar_today_rounded,
      'play' => Icons.sports_esports_rounded,
      'fish' => Icons.phishing_rounded,
      'harvest' => Icons.agriculture_rounded,
      _ => Icons.storefront_rounded,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: mission.completed
                    ? const [Color(0xFFFFF3C4), Color(0xFFFFD36B)]
                    : const [Color(0xFFEEF4FC), Color(0xFFDFEBFA)],
              ),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              icon,
              size: 19,
              color: mission.completed ? const Color(0xFF9A5B00) : _blue,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        mission.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _navy, fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4DC),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '+${mission.xpReward} XP',
                        style: const TextStyle(color: Color(0xFFB36B00), fontWeight: FontWeight.w900, fontSize: 9.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  mission.subtitle,
                  style: const TextStyle(color: Colors.black54, fontSize: 10.5),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: mission.ratio,
                          minHeight: 5.5,
                          backgroundColor: const Color(0xFFEBF0F7),
                          valueColor: AlwaysStoppedAnimation(
                            mission.completed ? const Color(0xFF2EC4B6) : _blue,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${mission.progress.clamp(0, mission.target)}/${mission.target}',
                      style: const TextStyle(color: Colors.black54, fontSize: 10, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          BouncyGameButton(
            onTap: mission.claimable ? () => onClaim(mission) : null,
            child: Container(
              width: 68,
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                gradient: mission.claimable
                    ? const LinearGradient(colors: [Color(0xFFFFD36B), _amber])
                    : null,
                color: mission.claimed
                    ? const Color(0xFFE6F6EC)
                    : mission.claimable
                        ? null
                        : const Color(0xFFF0F4FA),
                borderRadius: BorderRadius.circular(18),
                boxShadow: mission.claimable
                    ? const [BoxShadow(color: Color(0x55FF9F1C), blurRadius: 8, offset: Offset(0, 3))]
                    : null,
              ),
              child: Center(
                child: Text(
                  mission.claimed
                      ? 'Diklaim'
                      : mission.claimable
                          ? 'Klaim!'
                          : 'Jalan',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: mission.claimed
                        ? const Color(0xFF1A7F37)
                        : mission.claimable
                            ? _navy
                            : Colors.black45,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Glossy corporate Podium Leaderboard card with weekly/daily tabs.
class VillageLeaderboardCard extends StatefulWidget {
  const VillageLeaderboardCard({
    super.key,
    required this.userXp,
    this.userName = 'Kamu',
  });

  final int userXp;
  final String userName;

  @override
  State<VillageLeaderboardCard> createState() => _VillageLeaderboardCardState();
}

class _VillageLeaderboardCardState extends State<VillageLeaderboardCard> {
  bool _weekly = true;

  List<({String name, int xp, bool isMe, String badge})> _entries() {
    final base = _weekly
        ? [
            (name: 'Budi Santoso', xp: 420, isMe: false, badge: '🏆'),
            (name: 'Siti Rahma', xp: 355, isMe: false, badge: '🎣'),
            (name: 'Agus Wijaya', xp: 290, isMe: false, badge: '🌾'),
            (name: 'Dewi Lestari', xp: 210, isMe: false, badge: '🛒'),
          ]
        : [
            (name: 'Siti Rahma', xp: 120, isMe: false, badge: '🎣'),
            (name: 'Budi Santoso', xp: 95, isMe: false, badge: '🏆'),
            (name: 'Rina Amelia', xp: 75, isMe: false, badge: '🌾'),
            (name: 'Agus Wijaya', xp: 60, isMe: false, badge: '🛒'),
          ];
    final all = [
      ...base,
      (name: widget.userName, xp: widget.userXp, isMe: true, badge: '⭐'),
    ]..sort((a, b) => b.xp.compareTo(a.xp));
    return all;
  }

  @override
  Widget build(BuildContext context) {
    final ranked = _entries();
    final myRank = ranked.indexWhere((e) => e.isMe) + 1;
    final top3 = ranked.take(3).toList();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE3ECF7)),
        boxShadow: const [
          BoxShadow(color: Color(0x1410243D), blurRadius: 18, offset: Offset(0, 7)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0A2E66), _royal, Color(0xFF1A7AD9)],
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.emoji_events_rounded, color: _gold, size: 22),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Peringkat Arena Desa',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14.5),
                          ),
                          Text(
                            'Simulasi liga mingguan berdasarkan XP Arena',
                            style: TextStyle(color: Colors.white70, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                    _tabSwitch(),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (top3.length > 1)
                      Expanded(child: _podiumTile(rank: 2, entry: top3[1], height: 74, color: const Color(0xFFCFD8DC))),
                    const SizedBox(width: 8),
                    if (top3.isNotEmpty)
                      Expanded(child: _podiumTile(rank: 1, entry: top3[0], height: 96, color: _gold)),
                    const SizedBox(width: 8),
                    if (top3.length > 2)
                      Expanded(child: _podiumTile(rank: 3, entry: top3[2], height: 60, color: const Color(0xFFCD9C72))),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              children: [
                for (var i = 0; i < ranked.length; i++)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: ranked[i].isMe ? const Color(0xFFEAF3FF) : const Color(0xFFF7F9FD),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ranked[i].isMe ? _blue.withValues(alpha: 0.5) : const Color(0xFFECF1F8),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 24,
                          child: Text(
                            '#${i + 1}',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                              color: i == 0 ? const Color(0xFFB36B00) : _navy,
                            ),
                          ),
                        ),
                        Text(ranked[i].badge, style: const TextStyle(fontSize: 15)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            ranked[i].isMe ? '${ranked[i].name} (Kamu)' : ranked[i].name,
                            style: TextStyle(
                              color: _navy,
                              fontWeight: ranked[i].isMe ? FontWeight.w900 : FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        Text(
                          '${ranked[i].xp} XP',
                          style: TextStyle(
                            color: ranked[i].isMe ? _blue : Colors.black54,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 2),
                Text(
                  'Posisi kamu saat ini: #$myRank • Mainkan game & klaim misi untuk naik peringkat!',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black45, fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabSwitch() => Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _tabChip('Minggu', _weekly, () => setState(() => _weekly = true)),
            _tabChip('Hari', !_weekly, () => setState(() => _weekly = false)),
          ],
        ),
      );

  Widget _tabChip(String label, bool active, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? _navy : Colors.white70,
              fontWeight: FontWeight.w800,
              fontSize: 10,
            ),
          ),
        ),
      );

  Widget _podiumTile({
    required int rank,
    required ({String name, int xp, bool isMe, String badge}) entry,
    required double height,
    required Color color,
  }) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: rank == 1 ? 42 : 36,
            height: rank == 1 ? 42 : 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.2),
              border: Border.all(color: color, width: rank == 1 ? 2.5 : 1.8),
              boxShadow: rank == 1
                  ? const [BoxShadow(color: Color(0x88FFD36B), blurRadius: 12)]
                  : null,
            ),
            child: Center(child: Text(entry.badge, style: TextStyle(fontSize: rank == 1 ? 20 : 16))),
          ),
          const SizedBox(height: 4),
          Text(
            entry.name.split(' ').first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Container(
            height: height,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [color, color.withValues(alpha: 0.65)],
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, -2))],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '#$rank',
                  style: const TextStyle(color: _navy, fontWeight: FontWeight.w900, fontSize: 18),
                ),
                Text(
                  '${entry.xp} XP',
                  style: const TextStyle(color: _navy, fontWeight: FontWeight.w800, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      );
}
