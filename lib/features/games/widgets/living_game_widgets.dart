import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/app_tokens.dart';

const _ink = Color(0xFF10243D);
const _gold = Color(0xFFFFD36B);
const _amber = Color(0xFFFF9F2E);

/// Top HUD bar with player profile pill, animated XP bar, rolling coin balance,
/// mute toggle, and exit button.
class GameTopHud extends StatelessWidget {
  const GameTopHud({
    super.key,
    required this.name,
    required this.level,
    required this.xp,
    required this.xpMax,
    required this.coins,
    required this.coinKey,
    required this.onBack,
    required this.onSound,
    required this.muted,
    this.coinPulse = 0,
  });

  final String name;
  final int level, xp, xpMax, coins;
  final int coinPulse;
  final GlobalKey coinKey;
  final VoidCallback onBack, onSound;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Row(children: [
        _GlassPill(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                gradient: tokens.goldAccentGradient,
                boxShadow: [
                  BoxShadow(color: _amber.withValues(alpha: 0.35), blurRadius: 8),
                ],
              ),
              child: const Icon(Icons.person_rounded, color: Colors.white, size: 19),
            ),
            const SizedBox(width: 7),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
                Text(
                  'Lv. $level',
                  style: const TextStyle(
                    color: _gold,
                    fontWeight: FontWeight.w800,
                    fontSize: 9,
                  ),
                ),
              ],
            ),
          ]),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _GlassPill(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  const Icon(Icons.bolt_rounded, color: _gold, size: 13),
                  const SizedBox(width: 2),
                  Text(
                    'LV $level',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$xp/$xpMax XP',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ]),
                const SizedBox(height: 5),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: (xp / math.max(xpMax, 1)).clamp(0, 1)),
                  duration: const Duration(milliseconds: 550),
                  curve: Curves.easeOutCubic,
                  builder: (_, value, __) => ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      value: value,
                      minHeight: 5.5,
                      backgroundColor: Colors.white24,
                      valueColor: const AlwaysStoppedAnimation(_gold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        _PulseOnTrigger(
          trigger: coinPulse,
          child: _GlassPill(
            key: coinKey,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            borderColor: coinPulse > 0 ? _gold.withValues(alpha: .85) : null,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.monetization_on_rounded, color: _gold, size: 18),
              const SizedBox(width: 4),
              AnimatedCoinCounter(
                value: coins,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 4),
        _RoundGlassButton(
          icon: muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          onTap: onSound,
        ),
        const SizedBox(width: 4),
        _RoundGlassButton(icon: Icons.close_rounded, onTap: onBack),
      ]);
  }
}

class _PulseOnTrigger extends StatefulWidget {
  const _PulseOnTrigger({required this.trigger, required this.child});
  final int trigger;
  final Widget child;

  @override
  State<_PulseOnTrigger> createState() => _PulseOnTriggerState();
}

class _PulseOnTriggerState extends State<_PulseOnTrigger>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  @override
  void didUpdateWidget(covariant _PulseOnTrigger oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger && widget.trigger > 0) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (_, child) {
        final t = _controller.value;
        final scale = 1.0 + math.sin(t * math.pi) * 0.14;
        return Transform.scale(scale: scale, child: child);
      },
    );
  }
}

class GameSideActionRail extends StatelessWidget {
  const GameSideActionRail({super.key, required this.items});
  final List<(IconData, String)> items;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Colors.white, Color(0xFFE7F2F8)],
                  ),
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 5)),
                  ],
                ),
                child: Icon(item.$1, color: _ink, size: 24),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .42),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white54),
                ),
                child: Text(
                  item.$2,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 9,
                  ),
                ),
              ),
            ]),
          ),
      ]);
}

/// Bottom glassmorphic dock with quick tool buttons and a tactile primary CTA
/// button that pulses smoothly when [highlight] is true.
class GameBottomDock extends StatelessWidget {
  const GameBottomDock({
    super.key,
    required this.actions,
    required this.label,
    required this.stock,
    required this.enabled,
    required this.onAction,
    this.cooldown,
    this.onSelect,
    this.highlight = false,
    this.actionIcon = Icons.touch_app_rounded,
  });

  final List<(IconData, String)> actions;
  final String label;
  final String stock;
  final bool enabled;
  final VoidCallback onAction;
  final String? cooldown;
  final ValueChanged<int>? onSelect;
  final bool highlight;
  final IconData actionIcon;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                decoration: BoxDecoration(
                  color: const Color(0xD810243D),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white.withValues(alpha: .28)),
                  boxShadow: const [
                    BoxShadow(color: Color(0x44000000), blurRadius: 16, offset: Offset(0, 6)),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final (index, item) in actions.indexed)
                      BouncyGameButton(
                        onTap: onSelect == null ? null : () => onSelect!(index),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .15),
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(color: Colors.white.withValues(alpha: .2)),
                              ),
                              child: Icon(item.$1, color: Colors.white, size: 21),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.$2,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ]),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Column(mainAxisSize: MainAxisSize.min, children: [
          _ActionGlowWrapper(
            active: highlight && enabled,
            child: BouncyGameButton(
              onTap: enabled ? onAction : null,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: enabled ? 1.0 : 0.55,
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: highlight && enabled
                          ? const [Color(0xFFFFF3B0), Color(0xFFFFB703), Color(0xFFFB8500)]
                          : enabled
                              ? const [Color(0xFFFFE79B), _amber]
                              : const [Color(0xFFB0BEC5), Color(0xFF78909C)],
                    ),
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: (highlight && enabled
                                ? const Color(0xCCFF8F00)
                                : const Color(0xAA9A4B12))
                            .withValues(alpha: enabled ? 0.72 : 0.25),
                        blurRadius: highlight && enabled ? 24 : 16,
                        offset: const Offset(0, 7),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        actionIcon,
                        color: enabled ? const Color(0xFF6B340B) : Colors.white70,
                        size: 28,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: enabled ? const Color(0xFF5D2D0A) : Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xE010243D),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white54),
            ),
            child: Text(
              cooldown ?? stock,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 9.5,
              ),
            ),
          ),
        ]),
      ]);
}

class _ActionGlowWrapper extends StatefulWidget {
  const _ActionGlowWrapper({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_ActionGlowWrapper> createState() => _ActionGlowWrapperState();
}

class _ActionGlowWrapperState extends State<_ActionGlowWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _ActionGlowWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (_, child) {
        final v = Curves.easeInOut.transform(_controller.value);
        return Transform.scale(
          scale: 1.0 + v * 0.08,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: _gold.withValues(alpha: 0.45 * v),
                          blurRadius: 16 + 18 * v,
                          spreadRadius: 3 + 6 * v,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (child != null) child,
            ],
          ),
        );
      },
    );
  }
}

/// Elastic tactile button wrapper with haptic feedback.
class BouncyGameButton extends StatefulWidget {
  const BouncyGameButton({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<BouncyGameButton> createState() => _BouncyGameButtonState();
}

class _BouncyGameButtonState extends State<BouncyGameButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    lowerBound: .90,
    upperBound: 1.0,
  )..value = 1.0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null
            ? null
            : (_) {
                _controller.animateTo(.90, duration: const Duration(milliseconds: 65));
              },
        onTapCancel: () => _controller.animateTo(1.0, curve: Curves.elasticOut),
        onTapUp: (_) {
          _controller.animateTo(1.0, curve: Curves.elasticOut);
          HapticFeedback.lightImpact();
        },
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, child) => Transform.scale(scale: _controller.value, child: child),
          child: widget.child,
        ),
      );
}

/// Gentle continuous harmonic floating motion.
class LivingFloat extends StatefulWidget {
  const LivingFloat({
    super.key,
    required this.child,
    this.phase = 0,
    this.amplitude = 4,
    this.duration = const Duration(seconds: 4),
  });

  final Widget child;
  final double phase, amplitude;
  final Duration duration;

  @override
  State<LivingFloat> createState() => _LivingFloatState();
}

class _LivingFloatState extends State<LivingFloat> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.duration)..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (_, child) {
        final t = _controller.value * math.pi * 2 + widget.phase;
        return Transform.translate(
          offset: Offset(math.sin(t * 0.7) * 2.2, math.sin(t) * widget.amplitude),
          child: Transform.rotate(angle: math.sin(t) * .012, child: child),
        );
      },
    );
  }
}

/// Subtle cinematic pan-and-zoom motion so background art feels alive instead
/// of a frozen image.
class KenBurnsBackdrop extends StatefulWidget {
  const KenBurnsBackdrop({
    super.key,
    required this.child,
    this.scaleDelta = 0.055,
    this.panOffset = 10.0,
    this.duration = const Duration(seconds: 18),
  });

  final Widget child;
  final double scaleDelta;
  final double panOffset;
  final Duration duration;

  @override
  State<KenBurnsBackdrop> createState() => _KenBurnsBackdropState();
}

class _KenBurnsBackdropState extends State<KenBurnsBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.duration)..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (_, child) {
          final t = Curves.easeInOutSine.transform(_controller.value);
          final scale = 1.04 + t * widget.scaleDelta;
          final dx = math.sin(t * math.pi * 2) * widget.panOffset;
          final dy = math.cos(t * math.pi) * (widget.panOffset * 0.45);
          return Transform.translate(
            offset: Offset(dx, dy),
            child: Transform.scale(scale: scale, child: child),
          );
        },
      ),
    );
  }
}

/// Glossy diagonal light sweep for premium corporate fintech cards.
class ShimmerSweep extends StatefulWidget {
  const ShimmerSweep({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 3600),
    this.opacity = 0.22,
  });

  final Widget child;
  final Duration duration;
  final double opacity;

  @override
  State<ShimmerSweep> createState() => _ShimmerSweepState();
}

class _ShimmerSweepState extends State<ShimmerSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.duration)..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (_, __) {
                final x = -1.4 + _controller.value * 3.8;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(x - 0.5, -1),
                      end: Alignment(x + 0.5, 1),
                      colors: [
                        Colors.transparent,
                        Colors.white.withValues(alpha: widget.opacity),
                        Colors.transparent,
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Smooth staggered slide + fade entrance for hub cards and list items.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void initState() {
    super.initState();
    final delayMs = (widget.index * 90).clamp(0, 450);
    Future<void>.delayed(Duration(milliseconds: delayMs), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(curve),
        child: widget.child,
      ),
    );
  }
}

/// Smooth rolling integer counter for coin balances.
class AnimatedCoinCounter extends StatelessWidget {
  const AnimatedCoinCounter({super.key, required this.value, this.style});
  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: value.toDouble()),
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
        builder: (_, animatedValue, __) => Text(
          animatedValue.round().toString(),
          style: style,
        ),
      );
}

class AmbientSunbeamOverlay extends StatefulWidget {
  const AmbientSunbeamOverlay({super.key, this.particles = 18});
  final int particles;

  @override
  State<AmbientSunbeamOverlay> createState() => _AmbientSunbeamOverlayState();
}

class _AmbientSunbeamOverlayState extends State<AmbientSunbeamOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return IgnorePointer(
        child: CustomPaint(painter: _SunbeamPainter(.11, widget.particles, 0)),
      );
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, __) => CustomPaint(
            painter: _SunbeamPainter(
              .08 + .07 * ((math.sin(_controller.value * math.pi * 2) + 1) / 2),
              widget.particles,
              _controller.value,
            ),
          ),
        ),
      ),
    );
  }
}

class _SunbeamPainter extends CustomPainter {
  _SunbeamPainter(this.opacity, this.particles, this.phase);
  final double opacity;
  final int particles;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shader = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [
        Colors.white.withValues(alpha: opacity),
        Colors.transparent,
        const Color(0xFFFFD77A).withValues(alpha: opacity * .4),
      ],
    ).createShader(rect);
    canvas.drawRect(rect, Paint()..shader = shader);
    final p = Paint()..color = const Color(0xFFFFF2C2).withValues(alpha: .36);
    final w = math.max(size.width, 1).toDouble();
    final h = math.max(size.height, 1).toDouble();
    for (var i = 0; i < particles; i++) {
      final x = (i * 73.0 + phase * w * .15) % w;
      final y = (i * 137.0 - phase * h * .06 + h) % h;
      final r = i % 4 == 0 ? 2.1 : 1.2;
      canvas.drawCircle(Offset(x, y), r, p);
    }
  }

  @override
  bool shouldRepaint(covariant _SunbeamPainter old) =>
      old.opacity != opacity || old.particles != particles || old.phase != phase;
}

class FloatingSpeechBubble extends StatelessWidget {
  const FloatingSpeechBubble({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        transitionBuilder: (child, anim) => ScaleTransition(
          scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
          child: FadeTransition(opacity: anim, child: child),
        ),
        child: LivingFloat(
          key: ValueKey(text),
          phase: 1.2,
          amplitude: 2.5,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8E6),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _gold, width: 1.6),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 14, offset: Offset(0, 5)),
              ],
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _ink,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ),
      );
}

/// Floating upward reward text (e.g. "+5 Koin!", "COMBO x3!").
class FloatingRewardPopup extends StatefulWidget {
  const FloatingRewardPopup({super.key, required this.trigger, required this.text});
  final int trigger;
  final String text;

  @override
  State<FloatingRewardPopup> createState() => _FloatingRewardPopupState();
}

class _FloatingRewardPopupState extends State<FloatingRewardPopup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didUpdateWidget(covariant FloatingRewardPopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger && widget.trigger > 0) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, __) {
            if (!_controller.isAnimating || widget.text.isEmpty) {
              return const SizedBox.shrink();
            }
            final t = _controller.value;
            final y = -t * 72;
            final opacity = t < 0.2 ? t / 0.2 : (1.0 - (t - 0.2) / 0.8).clamp(0.0, 1.0);
            final scale = t < 0.22 ? 0.7 + Curves.easeOutBack.transform(t / 0.22) * 0.45 : 1.08;
            return Align(
              alignment: const Alignment(0, -0.05),
              child: Transform.translate(
                offset: Offset(0, y),
                child: Transform.scale(
                  scale: scale,
                  child: Opacity(
                    opacity: opacity,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFFE066), Color(0xFFFF9F1C)],
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [
                          BoxShadow(color: Color(0x88FF9F1C), blurRadius: 16),
                        ],
                      ),
                      child: Text(
                        widget.text,
                        style: const TextStyle(
                          color: _ink,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
}

/// Radial celebratory spark burst overlay.
class ParticleBurstOverlay extends StatefulWidget {
  const ParticleBurstOverlay({
    super.key,
    required this.trigger,
    this.color = _gold,
    this.count = 18,
  });

  final int trigger;
  final Color color;
  final int count;

  @override
  State<ParticleBurstOverlay> createState() => _ParticleBurstOverlayState();
}

class _ParticleBurstOverlayState extends State<ParticleBurstOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  @override
  void didUpdateWidget(covariant ParticleBurstOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger && widget.trigger > 0) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, __) {
            if (!_controller.isAnimating) return const SizedBox.shrink();
            return CustomPaint(
              painter: _ParticleBurstPainter(
                progress: _controller.value,
                color: widget.color,
                count: widget.count,
              ),
            );
          },
        ),
      );
}

class _ParticleBurstPainter extends CustomPainter {
  _ParticleBurstPainter({
    required this.progress,
    required this.color,
    required this.count,
  });

  final double progress;
  final Color color;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.48);
    final ease = Curves.easeOutCubic.transform(progress);
    final alpha = (1.0 - progress).clamp(0.0, 1.0);
    for (var i = 0; i < count; i++) {
      final angle = (i / count) * math.pi * 2 + (i % 3) * 0.14;
      final dist = (45 + (i % 5) * 28) * ease;
      final pos = center + Offset(math.cos(angle) * dist, math.sin(angle) * dist - ease * 18);
      final paintColor = i % 3 == 0 ? Colors.white : i % 2 == 0 ? color : const Color(0xFFFFB703);
      final paint = Paint()..color = paintColor.withValues(alpha: alpha);
      canvas.drawCircle(pos, (4.5 - ease * 2.5).clamp(1.2, 5.0), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticleBurstPainter old) => old.progress != progress;
}

class MicroScreenShake extends StatelessWidget {
  const MicroScreenShake({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) => active
      ? TweenAnimationBuilder<double>(
          tween: Tween(begin: 4.5, end: 0),
          duration: const Duration(milliseconds: 220),
          builder: (_, v, c) => Transform.translate(
            offset: Offset(math.sin(v * 9) * v, math.cos(v * 7) * v * 0.7),
            child: c,
          ),
          child: child,
        )
      : child;
}

class FoilRewardCard extends StatelessWidget {
  const FoilRewardCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.legendary = false,
  });

  final String title, subtitle;
  final bool legendary;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: ShimmerSweep(
          opacity: legendary ? 0.35 : 0.22,
          duration: const Duration(milliseconds: 1900),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: legendary
                    ? const [Color(0xFFFFEB99), Color(0xFFF5A623), Color(0xFFFFF3C4)]
                    : const [Color(0xFFE7F6FC), Color(0xFF81D4FA), Color(0xFFE1F5FE)],
              ),
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: (legendary ? _gold : Colors.lightBlueAccent).withValues(alpha: .55),
                  blurRadius: 24,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                legendary ? Icons.workspace_premium_rounded : Icons.card_giftcard_rounded,
                size: 40,
                color: _ink,
              ),
              const SizedBox(height: 6),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _ink, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ]),
          ),
        ),
      );
}

/// Multiple coins flying sequentially along a curved Bezier path into [target].
class FlyingCoinOverlay extends StatefulWidget {
  const FlyingCoinOverlay({super.key, required this.trigger, required this.target});
  final int trigger;
  final GlobalKey target;

  @override
  State<FlyingCoinOverlay> createState() => _FlyingCoinOverlayState();
}

class _FlyingCoinOverlayState extends State<FlyingCoinOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  @override
  void didUpdateWidget(covariant FlyingCoinOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger && widget.trigger > 0) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, __) {
            if (!_controller.isAnimating) return const SizedBox.shrink();
            final targetBox = widget.target.currentContext?.findRenderObject() as RenderBox?;
            final overlayBox = Overlay.of(context).context.findRenderObject() as RenderBox?;
            if (targetBox == null || overlayBox == null) return const SizedBox.shrink();
            final end = targetBox.localToGlobal(targetBox.size.center(Offset.zero), ancestor: overlayBox);
            final startBase = Offset(overlayBox.size.width * .5, overlayBox.size.height * .55);

            return Stack(
              children: [
                for (var i = 0; i < 7; i++)
                  Builder(builder: (_) {
                    final stagger = i * 0.065;
                    final raw = ((_controller.value - stagger) / (1.0 - stagger * 0.85)).clamp(0.0, 1.0);
                    if (raw <= 0) return const SizedBox.shrink();
                    final t = Curves.easeInOutCubic.transform(raw);
                    final start = startBase + Offset((i - 3) * 18.0, (i % 3) * 10.0);
                    final control = Offset(
                      (start.dx + end.dx) / 2 + (i.isEven ? -65 : 55),
                      math.min(start.dy, end.dy) - 120 - i * 8,
                    );
                    final point = Offset(
                      math.pow(1 - t, 2) * start.dx +
                          2 * (1 - t) * t * control.dx +
                          t * t * end.dx,
                      math.pow(1 - t, 2) * start.dy +
                          2 * (1 - t) * t * control.dy +
                          t * t * end.dy,
                    );
                    final opacity = raw > 0.85 ? (1.0 - raw) / 0.15 : 1.0;
                    return Positioned(
                      left: point.dx - 11,
                      top: point.dy - 11,
                      child: Transform.rotate(
                        angle: t * math.pi * 2.5 + i,
                        child: Opacity(
                          opacity: opacity.clamp(0.0, 1.0),
                          child: Container(
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(color: Color(0x88FFD36B), blurRadius: 8),
                              ],
                            ),
                            child: const Icon(
                              Icons.monetization_on_rounded,
                              color: _gold,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            );
          },
        ),
      );
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    this.borderColor,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: const Color(0xBA10243D),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: borderColor ?? Colors.white.withValues(alpha: .52),
                width: 1.25,
              ),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 4)),
              ],
            ),
            child: child,
          ),
        ),
      );
}

class _RoundGlassButton extends StatelessWidget {
  const _RoundGlassButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xBA10243D),
        shape: CircleBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: .35), width: 1.1),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Icon(icon, color: Colors.white, size: 17),
          ),
        ),
      );
}
