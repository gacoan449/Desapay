import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _ink = Color(0xFF17324D);
const _gold = Color(0xFFFFD36B);

class GameTopHud extends StatelessWidget {
  const GameTopHud({super.key, required this.name, required this.level, required this.xp, required this.xpMax, required this.coins, required this.coinKey, required this.onBack, required this.onSound, required this.muted});
  final String name;
  final int level, xp, xpMax, coins;
  final GlobalKey coinKey;
  final VoidCallback onBack, onSound;
  final bool muted;

  @override
  Widget build(BuildContext context) => Row(children: [
    _GlassPill(child: Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 34, height: 34, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2), gradient: const LinearGradient(colors: [Color(0xFFFFD36B), Color(0xFFE58B39)])), child: const Icon(Icons.person_rounded, color: Colors.white, size: 20)),
      const SizedBox(width: 7), Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)), Text('Level $level', style: const TextStyle(color: Colors.white70, fontSize: 9))]),
    ])),
    const SizedBox(width: 7),
    Expanded(child: _GlassPill(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [const Icon(Icons.bolt_rounded, color: _gold, size: 13), const SizedBox(width: 3), Text('LEVEL $level', style: const TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w800)), const Spacer(), Text('$xp/$xpMax XP', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800))]),
      const SizedBox(height: 5), TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: (xp / xpMax).clamp(0, 1)), duration: const Duration(milliseconds: 650), curve: Curves.easeOutCubic, builder: (_, value, __) => ClipRRect(borderRadius: BorderRadius.circular(20), child: LinearProgressIndicator(value: value, minHeight: 5, backgroundColor: Colors.white24, valueColor: const AlwaysStoppedAnimation(_gold)))),
    ]))),
    const SizedBox(width: 7),
    _GlassPill(key: coinKey, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.monetization_on_rounded, color: _gold, size: 18), const SizedBox(width: 4), Text('$coins', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13))])),
    const SizedBox(width: 4),
    _RoundGlassButton(icon: muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, onTap: onSound),
    const SizedBox(width: 4),
    _RoundGlassButton(icon: Icons.close_rounded, onTap: onBack),
  ]);
}

class GameSideActionRail extends StatelessWidget {
  const GameSideActionRail({super.key, required this.items});
  final List<(IconData, String)> items;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
    for (final item in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(children: [
      Container(width: 48, height: 48, decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white, Color(0xFFE7F2F8)]), border: Border.all(color: Colors.white, width: 2), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 5))]), child: Icon(item.$1, color: _ink, size: 24)),
      const SizedBox(height: 4), Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.black.withValues(alpha: .42), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white54)), child: Text(item.$2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 9))),
    ])),
  ]);
}

class GameBottomDock extends StatelessWidget {
  const GameBottomDock({super.key, required this.actions, required this.label, required this.stock, required this.enabled, required this.onAction, this.cooldown, this.onSelect});
  final List<(IconData, String)> actions;
  final String label;
  final String stock;
  final bool enabled;
  final VoidCallback onAction;
  final String? cooldown;
  final ValueChanged<int>? onSelect;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
    Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(25), child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: Container(padding: const EdgeInsets.fromLTRB(9, 12, 9, 12), decoration: BoxDecoration(color: const Color(0xCC18334B), borderRadius: BorderRadius.circular(25), border: Border.all(color: Colors.white.withValues(alpha: .28))), child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [for (final (index, item) in actions.indexed) InkWell(onTap: onSelect == null ? null : () => onSelect!(index), borderRadius: BorderRadius.circular(14), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: Column(mainAxisSize: MainAxisSize.min, children: [Container(width: 38, height: 38, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .14), borderRadius: BorderRadius.circular(13)), child: Icon(item.$1, color: Colors.white, size: 21)), const SizedBox(height: 4), Text(item.$2, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700))])))]))))),
    const SizedBox(width: 10),
    Column(mainAxisSize: MainAxisSize.min, children: [
      BouncyGameButton(onTap: enabled ? onAction : null, child: Container(width: 76, height: 76, decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFE79B), Color(0xFFFFA52D)]), border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: Color(0xAA9A4B12), blurRadius: 18, offset: Offset(0, 8))]), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.touch_app_rounded, color: Color(0xFF713C12), size: 28), Text(label, style: const TextStyle(color: Color(0xFF713C12), fontSize: 10, fontWeight: FontWeight.w900))]))),
      const SizedBox(height: 4), Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: const Color(0xDD18334B), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white54)), child: Text(cooldown ?? stock, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 9))),
    ]),
  ]);
}

class BouncyGameButton extends StatefulWidget {
  const BouncyGameButton({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  State<BouncyGameButton> createState() => _BouncyGameButtonState();
}
class _BouncyGameButtonState extends State<BouncyGameButton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), lowerBound: .9, upperBound: 1)..value = 1;
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => GestureDetector(onTapDown: widget.onTap == null ? null : (_) { _controller.animateTo(.9, duration: const Duration(milliseconds: 70)); }, onTapCancel: () => _controller.animateTo(1, curve: Curves.elasticOut), onTapUp: (_) { _controller.animateTo(1, curve: Curves.elasticOut); HapticFeedback.lightImpact(); }, onTap: widget.onTap, child: AnimatedBuilder(animation: _controller, builder: (_, child) => Transform.scale(scale: _controller.value, child: child), child: widget.child));
}

class LivingFloat extends StatefulWidget {
  const LivingFloat({super.key, required this.child, this.phase = 0, this.amplitude = 4});
  final Widget child;
  final double phase, amplitude;
  @override
  State<LivingFloat> createState() => _LivingFloatState();
}
class _LivingFloatState extends State<LivingFloat> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(animation: _controller, child: widget.child, builder: (_, child) { final t = _controller.value * math.pi * 2 + widget.phase; return Transform.translate(offset: Offset(math.sin(t) * 2, math.sin(t) * widget.amplitude), child: Transform.rotate(angle: math.sin(t) * .012, child: child)); });
  }
}

class AmbientSunbeamOverlay extends StatefulWidget {
  const AmbientSunbeamOverlay({super.key, this.particles = 18});
  final int particles;
  @override
  State<AmbientSunbeamOverlay> createState() => _AmbientSunbeamOverlayState();
}
class _AmbientSunbeamOverlayState extends State<AmbientSunbeamOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return IgnorePointer(child: CustomPaint(painter: _SunbeamPainter(.11, widget.particles)));
    return IgnorePointer(child: RepaintBoundary(child: AnimatedBuilder(animation: _controller, builder: (_, __) => CustomPaint(painter: _SunbeamPainter(.08 + .08 * ((math.sin(_controller.value * math.pi * 2) + 1) / 2), widget.particles)))));
  }
}
class _SunbeamPainter extends CustomPainter {
  _SunbeamPainter(this.opacity, this.particles);
  final double opacity;
  final int particles;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shader = LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Colors.white.withValues(alpha: opacity), Colors.transparent, const Color(0xFFFFD77A).withValues(alpha: opacity * .35)]).createShader(rect);
    canvas.drawRect(rect, Paint()..shader = shader);
    final p = Paint()..color = const Color(0xFFFFF0B7).withValues(alpha: .32);
    for (var i=0;i<particles;i++) { final x=(i*73.0)%math.max(size.width,1).toDouble(); final y=(i*137.0)%math.max(size.height,1).toDouble(); canvas.drawCircle(Offset(x,y), i%4==0?1.8:1, p); }
  }
  @override
  bool shouldRepaint(covariant _SunbeamPainter old) => old.opacity != opacity || old.particles != particles;
}

class FloatingSpeechBubble extends StatelessWidget {
  const FloatingSpeechBubble({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => LivingFloat(phase: 1.2, child: Container(padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9), decoration: BoxDecoration(color: const Color(0xFFFFF4D8), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFFFD36B), width: 1.5), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 5))]), child: Text(text, style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 11))));
}

class MicroScreenShake extends StatelessWidget {
  const MicroScreenShake({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;
  @override
  Widget build(BuildContext context) => active ? TweenAnimationBuilder<double>(tween: Tween(begin: 3, end: 0), duration: const Duration(milliseconds: 180), builder: (_, v, c) => Transform.translate(offset: Offset(math.sin(v*10)*v, math.cos(v*8)*v, ), child: c), child: child) : child;
}

class FoilRewardCard extends StatelessWidget {
  const FoilRewardCard({super.key, required this.title, required this.subtitle, this.legendary = false});
  final String title, subtitle;
  final bool legendary;
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: LinearGradient(colors: legendary ? const [Color(0xFFFFE7A0), Color(0xFFE9A72F), Color(0xFFFFF4CC)] : const [Color(0xFFE5F4F7), Color(0xFF7DC6D5)]), border: Border.all(color: Colors.white, width: 2), boxShadow: [BoxShadow(color: (legendary ? _gold : Colors.white).withValues(alpha: .6), blurRadius: 22)]), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(legendary ? Icons.workspace_premium_rounded : Icons.card_giftcard_rounded, size: 36, color: _ink), Text(title, style: const TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.w900)), Text(subtitle, style: const TextStyle(color: _ink, fontWeight: FontWeight.w700))]));
}

class FlyingCoinOverlay extends StatefulWidget {
  const FlyingCoinOverlay({super.key, required this.trigger, required this.target});
  final int trigger;
  final GlobalKey target;
  @override
  State<FlyingCoinOverlay> createState() => _FlyingCoinOverlayState();
}
class _FlyingCoinOverlayState extends State<FlyingCoinOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 850));
  @override
  void didUpdateWidget(covariant FlyingCoinOverlay oldWidget) { super.didUpdateWidget(oldWidget); if (oldWidget.trigger != widget.trigger && widget.trigger > 0) _controller.forward(from: 0); }
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => IgnorePointer(child: AnimatedBuilder(animation: _controller, builder: (_, __) {
    if (!_controller.isAnimating) return const SizedBox.shrink();
    final target = widget.target.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (target == null || overlay == null) return const SizedBox.shrink();
    final end = target.localToGlobal(target.size.center(Offset.zero), ancestor: overlay);
    final start = Offset(overlay.size.width*.48, overlay.size.height*.58);
    final t = Curves.easeInCubic.transform(_controller.value);
    final control = Offset((start.dx+end.dx)/2-60, math.min(start.dy,end.dy)-150);
    final point = Offset((math.pow(1-t,2)*start.dx+2*(1-t)*t*control.dx+t*t*end.dx).toDouble(), (math.pow(1-t,2)*start.dy+2*(1-t)*t*control.dy+t*t*end.dy).toDouble());
    return Stack(children: [for(var i=0;i<6;i++) Positioned(left:point.dx+math.sin(i*2.1)*14,top:point.dy+math.cos(i*1.7)*12,child:Transform.rotate(angle:t*math.pi*2+i,child:Icon(Icons.monetization_on_rounded,color:_gold.withValues(alpha:1-t),size:18)))]);
  }));
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({super.key, required this.child, this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 6)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(30), child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: Container(padding: padding, decoration: BoxDecoration(color: const Color(0xAA17324D), borderRadius: BorderRadius.circular(30), border: Border.all(color: Colors.white.withValues(alpha: .55), width: 1.2), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 9, offset: Offset(0, 4))]), child: child)));
}
class _RoundGlassButton extends StatelessWidget {
  const _RoundGlassButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(color: const Color(0xAA17324D), shape: const CircleBorder(), child: InkWell(onTap:onTap,customBorder:const CircleBorder(),child: Padding(padding: const EdgeInsets.all(9),child: Icon(icon,color:Colors.white,size:17))));
}
