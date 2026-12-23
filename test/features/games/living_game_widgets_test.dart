import 'package:desapay/features/games/services/game_progress_store.dart';
import 'package:desapay/features/games/widgets/corporate_game_hub_widgets.dart';
import 'package:desapay/features/games/widgets/desamart_scene_overlay.dart';
import 'package:desapay/features/games/widgets/farming_scene_overlay.dart';
import 'package:desapay/features/games/widgets/fishing_scene_overlay.dart';
import 'package:desapay/features/games/widgets/living_game_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('FishingSceneOverlay shows bite callout and triggers tap', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FishingSceneOverlay(
            phase: FishingPhase.bite,
            reelProgress: 0,
            biteTimeRatio: 0.7,
            albumCount: 3,
            onTapWater: () => tapped = true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('TARIK!'), findsOneWidget);
    expect(find.text('SAMBARAN! KETUK TARIK!'), findsOneWidget);

    await tester.tap(find.text('TARIK!'));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('FarmingSceneOverlay shows stage stepper and harvest cue', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FarmingSceneOverlay(
            cropStage: 3,
            energy: 6,
            harvests: 4,
            growthProgress: 1.0,
            isGrowing: false,
            onPlotTap: () => tapped = true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Ketuk sawah untuk PANEN!'), findsOneWidget);
    expect(find.text('Lumbung: 4 panen  •  Energi: 6/8'), findsOneWidget);

    await tester.tap(find.text('Ketuk sawah untuk PANEN!'));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('DesaMartSceneOverlay renders order ticket, combo badge, and picks veggies', (tester) async {
    int? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesaMartSceneOverlay(
            vegetables: const ['🌶️', '🍆', '🥬', '🥕', '🍅'],
            order: const [0, 2],
            patience: 0.8,
            served: 5,
            upgradeLevel: 2,
            busy: false,
            combo: 3,
            onPick: (i) => picked = i,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('COMBO x3 🔥'), findsOneWidget);
    expect(find.text('Lapak Lv. 2 • 5 pembeli'), findsOneWidget);
    expect(find.text('Pesanan Pembeli'), findsOneWidget);

    await tester.tap(find.text('🥕'));
    await tester.pump();
    expect(picked, 3);
  });

  testWidgets('AnimatedCoinCounter settles at target value', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedCoinCounter(value: 125),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('125'), findsOneWidget);
  });

  testWidgets('DailyStreakStrip renders 7 days and triggers check-in', (tester) async {
    var clicked = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyStreakStrip(
            streakDay: 3,
            checkedInToday: false,
            onCheckIn: () => clicked = true,
          ),
        ),
      ),
    );
    expect(find.text('Check-in Beruntun 7 Hari'), findsOneWidget);
    expect(find.text('H1'), findsOneWidget);
    expect(find.text('H7'), findsOneWidget);

    await tester.tap(find.text('Klaim'));
    await tester.pump();
    expect(clicked, isTrue);
  });

  testWidgets('DailyMissionsCard claims completed mission', (tester) async {
    GameMission? claimed;
    const missions = [
      GameMission(
        id: 'play',
        title: 'Mainkan Mini-Game',
        subtitle: 'Buka & mainkan 1 permainan desa',
        progress: 1,
        target: 1,
        xpReward: 20,
        claimed: false,
      ),
      GameMission(
        id: 'fish',
        title: 'Strike di Kali Desa',
        subtitle: 'Tangkap 2 ikan segar',
        progress: 1,
        target: 2,
        xpReward: 30,
        claimed: false,
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DailyMissionsCard(
              missions: missions,
              onClaim: (m) => claimed = m,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Misi Harian Arena'), findsOneWidget);
    expect(find.text('1 siap klaim!'), findsOneWidget);

    await tester.tap(find.text('Klaim!'));
    await tester.pump();
    expect(claimed?.id, 'play');
  });

  testWidgets('VillageLeaderboardCard switches between Mingguan and Harian', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VillageLeaderboardCard(userXp: 180),
          ),
        ),
      ),
    );
    expect(find.text('Peringkat Arena Desa'), findsOneWidget);
    expect(find.text('Kamu (Kamu)'), findsOneWidget);

    await tester.tap(find.text('Hari'));
    await tester.pumpAndSettle();
    expect(find.text('Rina Amelia'), findsOneWidget);
  });
}
