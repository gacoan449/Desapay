import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Interactive animated rice-field overlay for Lumbung Padi Desa.
/// Shows 4 swaying crop plots that visually grow across Bibit -> Hijau ->
/// Menguning -> Panen, plus a clear 4-step care stepper.
class FarmingSceneOverlay extends StatefulWidget {
  const FarmingSceneOverlay({
    super.key,
    required this.cropStage,
    required this.energy,
    required this.harvests,
    required this.growthProgress,
    required this.isGrowing,
    required this.onPlotTap,
  });

  final int cropStage; // 0..3
  final int energy;
  final int harvests;
  final double growthProgress; // 0..1 while growing
  final bool isGrowing;
  final VoidCallback onPlotTap;

  @override
  State<FarmingSceneOverlay> createState() => _FarmingSceneOverlayState();
}

class _FarmingSceneOverlayState extends State<FarmingSceneOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  )..repeat(reverse: true);

  static const _stageLabels = ['Bibit', 'Hijau', 'Menguning', 'Siap Panen!'];
  static const _stageIcons = [
    Icons.water_drop_rounded,
    Icons.eco_rounded,
    Icons.grass_rounded,
    Icons.agriculture_rounded,
  ];
  static const _stageColors = [
    Color(0xFF4FC3F7),
    Color(0xFF66BB6A),
    Color(0xFFFFCA28),
    Color(0xFFFFA000),
  ];

  @override
  void dispose() {
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stageColor = _stageColors[widget.cropStage.clamp(0, 3)];
    final isHarvestReady = widget.cropStage == 3 && !widget.isGrowing;

    return Stack(
      children: [
        // Stage progression stepper
        Positioned(
          top: 76,
          left: 16,
          right: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xCC10243D),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i <= widget.cropStage
                                ? _stageColors[i]
                                : Colors.white.withValues(alpha: 0.16),
                            border: Border.all(
                              color: i == widget.cropStage ? Colors.white : Colors.transparent,
                              width: 2,
                            ),
                            boxShadow: i == widget.cropStage
                                ? [BoxShadow(color: _stageColors[i].withValues(alpha: 0.7), blurRadius: 10)]
                                : null,
                          ),
                          child: Icon(
                            _stageIcons[i],
                            size: 15,
                            color: i <= widget.cropStage ? const Color(0xFF10243D) : Colors.white60,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _stageLabels[i].split(' ').first,
                          style: TextStyle(
                            color: i == widget.cropStage ? Colors.white : Colors.white60,
                            fontSize: 9.5,
                            fontWeight: i == widget.cropStage ? FontWeight.w900 : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (i < 3)
                    Container(
                      width: 14,
                      height: 2.5,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: i < widget.cropStage ? _stageColors[i] : Colors.white24,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        // Interactive swaying 2x2 paddy plots
        Align(
          alignment: const Alignment(0, 0.08),
          child: GestureDetector(
            onTap: widget.onPlotTap,
            child: Container(
              width: 260,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x441B3B24),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: isHarvestReady
                      ? const Color(0xFFFFD36B)
                      : Colors.white.withValues(alpha: 0.35),
                  width: isHarvestReady ? 2.5 : 1.4,
                ),
                boxShadow: isHarvestReady
                    ? const [BoxShadow(color: Color(0x66FFD36B), blurRadius: 22)]
                    : const [BoxShadow(color: Colors.black26, blurRadius: 14)],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildPlot(0),
                      const SizedBox(width: 10),
                      _buildPlot(1),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildPlot(2),
                      const SizedBox(width: 10),
                      _buildPlot(3),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xCC10243D),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      widget.isGrowing
                          ? 'Menunggu tumbuh ${(widget.growthProgress * 100).round()}%...'
                          : isHarvestReady
                              ? 'Ketuk sawah untuk PANEN!'
                              : 'Tahap: ${_stageLabels[widget.cropStage]} • Ketuk untuk rawat',
                      style: TextStyle(
                        color: isHarvestReady ? const Color(0xFFFFD36B) : Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Bottom stats chip
        Positioned(
          bottom: 118,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xCC10243D),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: stageColor.withValues(alpha: 0.7)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Text('🌾', style: TextStyle(fontSize: 14)),
                const SizedBox(width: 6),
                Text(
                  'Lumbung: ${widget.harvests} panen  •  Energi: ${widget.energy}/8',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                  ),
                ),
              ]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlot(int index) {
    final stage = widget.cropStage.clamp(0, 3);
    final stalkHeight = 16.0 + stage * 11.0;
    final soilColor = switch (stage) {
      0 => const Color(0xFF5D4037),
      1 => const Color(0xFF3E6B48),
      2 => const Color(0xFF5F7D3B),
      _ => const Color(0xFF7B6B28),
    };
    final emoji = switch (stage) {
      0 => '💧',
      1 => '🌱',
      2 => '🌿',
      _ => '🌾',
    };

    return AnimatedContainer(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      width: 110,
      height: 76,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [soilColor, soilColor.withValues(alpha: 0.78)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: stage == 3 ? const Color(0xFFFFE082) : Colors.white.withValues(alpha: 0.35),
          width: stage == 3 ? 2 : 1.2,
        ),
      ),
      child: AnimatedBuilder(
        animation: _sway,
        builder: (_, __) {
          final wave = math.sin(_sway.value * math.pi * 2 + index * 0.9);
          return Stack(
            alignment: Alignment.center,
            children: [
              // Subtle water shimmer bar
              if (stage <= 1)
                Positioned(
                  bottom: 10,
                  child: Container(
                    width: 68,
                    height: 6,
                    decoration: BoxDecoration(
                      color: Colors.lightBlueAccent.withValues(alpha: 0.25 + wave.abs() * 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              Transform.rotate(
                angle: wave * (stage >= 2 ? 0.12 : 0.05),
                alignment: Alignment.bottomCenter,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  transform: Matrix4.identity()..scaleByDouble(1.0 + stage * 0.12, 1.0 + stage * 0.12, 1.0, 1.0),
                  transformAlignment: Alignment.center,
                  child: Text(
                    emoji,
                    style: TextStyle(fontSize: stalkHeight.clamp(22, 38)),
                  ),
                ),
              ),
              if (stage == 3 && !widget.isGrowing)
                Positioned(
                  top: 6,
                  right: 8,
                  child: Opacity(
                    opacity: 0.55 + wave.abs() * 0.45,
                    child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFFFF3B0), size: 15),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
