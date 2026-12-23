import 'package:flutter/material.dart';

import 'living_game_widgets.dart';

/// Interactive animated stall overlay for DesaMart.
/// Displays a lively customer order ticket, color-shifting patience meter,
/// combo counter, and crisp tactile vegetable crate buttons.
class DesaMartSceneOverlay extends StatelessWidget {
  const DesaMartSceneOverlay({
    super.key,
    required this.vegetables,
    required this.order,
    required this.patience,
    required this.served,
    required this.upgradeLevel,
    required this.busy,
    required this.combo,
    required this.onPick,
  });

  final List<String> vegetables;
  final List<int> order;
  final double patience; // 0..1
  final int served;
  final int upgradeLevel;
  final bool busy;
  final int combo;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final moodColor = patience > 0.55
        ? const Color(0xFF2EC4B6)
        : patience > 0.28
            ? const Color(0xFFFFB703)
            : const Color(0xFFE63946);
    final moodEmoji = patience > 0.55
        ? '😊'
        : patience > 0.28
            ? '😐'
            : '😠';
    final isReady = order.isEmpty;

    return Stack(
      children: [
        // Top status pill row
        Positioned(
          top: 76,
          left: 16,
          right: 16,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xCC10243D),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.storefront_rounded, color: Color(0xFFFFD36B), size: 15),
                  const SizedBox(width: 5),
                  Text(
                    'Lapak Lv. $upgradeLevel • $served pembeli',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ]),
              ),
              const Spacer(),
              if (combo >= 2)
                AnimatedScale(
                  scale: 1,
                  duration: const Duration(milliseconds: 250),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF9F1C), Color(0xFFE71D36)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [BoxShadow(color: Color(0x88FF9F1C), blurRadius: 10)],
                    ),
                    child: Text(
                      'COMBO x$combo 🔥',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Floating animated customer order ticket
        Align(
          alignment: const Alignment(0, -0.06),
          child: LivingFloat(
            amplitude: 3,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 22),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                color: const Color(0xF8FFF9EB),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: isReady ? const Color(0xFF2EC4B6) : const Color(0xFFFFD36B),
                  width: 2.2,
                ),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 18, offset: Offset(0, 8)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(moodEmoji, style: const TextStyle(fontSize: 28)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isReady ? 'Pesanan lengkap!' : 'Pesanan Pembeli',
                              style: const TextStyle(
                                color: Color(0xFF10243D),
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: LinearProgressIndicator(
                                value: patience.clamp(0.0, 1.0),
                                minHeight: 7,
                                backgroundColor: const Color(0xFFE0E6ED),
                                valueColor: AlwaysStoppedAnimation(moodColor),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: isReady
                        ? Container(
                            key: const ValueKey('ready'),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE0F7F4),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFF2EC4B6)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.check_circle_rounded, color: Color(0xFF1B9AAA), size: 18),
                                SizedBox(width: 6),
                                Text(
                                  'Tekan tombol LAYANI di bawah!',
                                  style: TextStyle(
                                    color: Color(0xFF10243D),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Wrap(
                            key: ValueKey(order.join(',')),
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final idx in order)
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: const Color(0xFFFFD36B), width: 1.6),
                                    boxShadow: const [
                                      BoxShadow(color: Color(0x18000000), blurRadius: 6, offset: Offset(0, 3)),
                                    ],
                                  ),
                                  child: Center(
                                    child: Text(
                                      vegetables[idx],
                                      style: const TextStyle(fontSize: 25),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Vegetable crate tray
        Align(
          alignment: const Alignment(0, 0.34),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xD810243D),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
              boxShadow: const [
                BoxShadow(color: Colors.black38, blurRadius: 16, offset: Offset(0, 6)),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < vegetables.length; i++)
                  Builder(builder: (_) {
                    final needed = order.contains(i);
                    return BouncyGameButton(
                      onTap: busy ? null : () => onPick(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: needed ? const Color(0xFFFFF8E6) : Colors.white.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: needed ? const Color(0xFFFFB703) : Colors.white54,
                            width: needed ? 2.4 : 1.2,
                          ),
                          boxShadow: needed
                              ? const [BoxShadow(color: Color(0x88FFB703), blurRadius: 12)]
                              : null,
                        ),
                        child: Center(
                          child: Text(
                            vegetables[i],
                            style: const TextStyle(fontSize: 28),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
