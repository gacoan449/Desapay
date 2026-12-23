import 'dart:math' as math;

import 'package:flutter/material.dart';

enum FishingPhase { idle, waiting, bite, reeling }

/// Interactive animated pond overlay for Mancing di Kali Desa.
/// Renders water ripples, swaying fishing line, bobbing float, urgent bite
/// target ring, and reeling tension indicator.
class FishingSceneOverlay extends StatefulWidget {
  const FishingSceneOverlay({
    super.key,
    required this.phase,
    required this.reelProgress,
    required this.biteTimeRatio,
    required this.albumCount,
    required this.onTapWater,
    this.lastCatch,
  });

  final FishingPhase phase;
  final double reelProgress;
  final double biteTimeRatio;
  final int albumCount;
  final VoidCallback onTapWater;
  final String? lastCatch;

  @override
  State<FishingSceneOverlay> createState() => _FishingSceneOverlayState();
}

class _FishingSceneOverlayState extends State<FishingSceneOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isBite = widget.phase == FishingPhase.bite;
    final isReeling = widget.phase == FishingPhase.reeling;
    final isWaiting = widget.phase == FishingPhase.waiting;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onTapWater,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _loop,
            builder: (_, __) => CustomPaint(
              painter: _FishingPondPainter(
                phase: widget.phase,
                tick: _loop.value,
                reelProgress: widget.reelProgress,
              ),
            ),
          ),
          // Status badge near top center
          Positioned(
            top: 76,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xCC10243D),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isBite
                        ? const Color(0xFFFFD36B)
                        : Colors.white.withValues(alpha: 0.4),
                    width: isBite ? 1.8 : 1,
                  ),
                  boxShadow: isBite
                      ? const [BoxShadow(color: Color(0x88FFD36B), blurRadius: 14)]
                      : null,
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(
                    isBite
                        ? Icons.priority_high_rounded
                        : isReeling
                            ? Icons.sync_rounded
                            : Icons.phishing_rounded,
                    color: isBite ? const Color(0xFFFFD36B) : Colors.lightBlueAccent,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    switch (widget.phase) {
                      FishingPhase.idle => 'Koleksi Ikan: ${widget.albumCount} • Ketuk air / LEMPAR',
                      FishingPhase.waiting => 'Menunggu sambaran ikan...',
                      FishingPhase.bite => 'SAMBARAN! KETUK TARIK!',
                      FishingPhase.reeling => 'GULUNG CEPAT! ${(widget.reelProgress * 100).round()}%',
                    },
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ]),
              ),
            ),
          ),
          // Urgent pulsing TARIK target ring right on the bobber
          if (isBite)
            AnimatedBuilder(
              animation: _loop,
              builder: (_, __) {
                final pulse = (math.sin(_loop.value * math.pi * 6) + 1) / 2;
                return Align(
                  alignment: const Alignment(0.18, 0.14),
                  child: Transform.scale(
                    scale: 0.92 + pulse * 0.18,
                    child: Container(
                      width: 108,
                      height: 108,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFFF9F1C).withValues(alpha: 0.24 + pulse * 0.16),
                        border: Border.all(
                          color: const Color(0xFFFFF3B0),
                          width: 3.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFFB703).withValues(alpha: 0.7),
                            blurRadius: 24 + pulse * 14,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.touch_app_rounded, color: Colors.white, size: 32),
                            Text(
                              'TARIK!',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                letterSpacing: 1.0,
                                shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          // Reeling tug-of-war gauge with moving fish icon
          if (isReeling)
            Align(
              alignment: const Alignment(0, 0.18),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: BoxDecoration(
                  color: const Color(0xDD10243D),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFFFD36B), width: 1.6),
                  boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 16)],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text(
                    'TARIK IKAN KE TEPI!',
                    style: TextStyle(
                      color: Color(0xFFFFD36B),
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(builder: (_, constraints) {
                    final w = constraints.maxWidth;
                    final pos = widget.reelProgress.clamp(0.0, 1.0);
                    return SizedBox(
                      height: 30,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Container(
                            height: 12,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              color: Colors.white12,
                            ),
                          ),
                          FractionallySizedBox(
                            widthFactor: pos,
                            child: Container(
                              height: 12,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                gradient: const LinearGradient(
                                  colors: [Color(0xFF00C9FF), Color(0xFF92FE9D), Color(0xFFFFD36B)],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: (pos * (w - 28)).clamp(0, w - 28),
                            child: AnimatedBuilder(
                              animation: _loop,
                              builder: (_, __) => Transform.rotate(
                                angle: math.sin(_loop.value * math.pi * 10) * 0.16,
                                child: const Text('🐟', style: TextStyle(fontSize: 22)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ]),
              ),
            ),
          // Gentle waiting hint
          if (isWaiting)
            Align(
              alignment: const Alignment(0.18, 0.24),
              child: AnimatedBuilder(
                animation: _loop,
                builder: (_, __) {
                  final dots = '.' * ((_loop.value * 4).floor() % 4);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xAA10243D),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      'Fokus ke pelampung$dots',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _FishingPondPainter extends CustomPainter {
  _FishingPondPainter({
    required this.phase,
    required this.tick,
    required this.reelProgress,
  });

  final FishingPhase phase;
  final double tick;
  final double reelProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final rodTip = Offset(size.width * 0.36, size.height * 0.36);
    final bobberBase = Offset(
      size.width * (phase == FishingPhase.reeling ? 0.59 - reelProgress * 0.15 : 0.59),
      size.height * (phase == FishingPhase.reeling ? 0.58 - reelProgress * 0.08 : 0.58),
    );

    final angle = tick * math.pi * 2;
    final bobOffset = switch (phase) {
      FishingPhase.idle => Offset(0, math.sin(angle) * 3),
      FishingPhase.waiting => Offset(math.sin(angle * 1.4) * 3, math.sin(angle * 2.2) * 4.5),
      FishingPhase.bite => Offset(math.sin(angle * 12) * 5, 6 + math.sin(angle * 14) * 7),
      FishingPhase.reeling => Offset(math.sin(angle * 10) * 6, math.cos(angle * 8) * 5),
    };
    final bobber = bobberBase + bobOffset;

    // Expanding pond ripples
    final rippleCount = phase == FishingPhase.bite || phase == FishingPhase.reeling ? 4 : 2;
    for (var i = 0; i < rippleCount; i++) {
      final p = (tick * (phase == FishingPhase.bite ? 2.2 : 1.0) + i / rippleCount) % 1.0;
      final rx = (22 + p * (phase == FishingPhase.bite ? 88 : 54));
      final ry = rx * 0.34;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (1 - p) * (phase == FishingPhase.bite ? 3.2 : 2.0)
        ..color = Colors.white.withValues(alpha: (1 - p) * (phase == FishingPhase.bite ? 0.72 : 0.38));
      canvas.drawOval(
        Rect.fromCenter(center: bobberBase + const Offset(0, 6), width: rx * 2, height: ry * 2),
        paint,
      );
    }

    // Swimming subtle fish shadows beneath the water
    final fishPaint = Paint()..color = const Color(0xFF0A2A3B).withValues(alpha: 0.28);
    for (var i = 0; i < 3; i++) {
      final t = (tick + i * 0.33) % 1.0;
      final fx = size.width * (0.2 + 0.6 * ((math.sin(t * math.pi * 2 + i) + 1) / 2));
      final fy = size.height * (0.62 + i * 0.055);
      canvas.drawOval(Rect.fromCenter(center: Offset(fx, fy), width: 32, height: 10), fishPaint);
    }

    // Only draw active fishing line & bobber when cast or reeling
    if (phase != FishingPhase.idle) {
      final linePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..strokeWidth = phase == FishingPhase.reeling ? 2.2 : 1.4
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(rodTip.dx, rodTip.dy);
      final sag = phase == FishingPhase.reeling ? 8.0 : 38.0;
      path.quadraticBezierTo(
        (rodTip.dx + bobber.dx) / 2 - 14,
        (rodTip.dy + bobber.dy) / 2 + sag,
        bobber.dx,
        bobber.dy,
      );
      canvas.drawPath(path, linePaint);

      // Red & white fishing float (pelampung)
      canvas.drawCircle(bobber, 9.5, Paint()..color = Colors.white);
      canvas.drawArc(
        Rect.fromCircle(center: bobber, radius: 9.5),
        math.pi,
        math.pi,
        true,
        Paint()..color = const Color(0xFFE53935),
      );
      canvas.drawLine(
        bobber - const Offset(0, 9.5),
        bobber - const Offset(0, 17),
        Paint()
          ..color = const Color(0xFFFFD36B)
          ..strokeWidth = 2.4,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FishingPondPainter old) =>
      old.tick != tick || old.phase != phase || old.reelProgress != reelProgress;
}
