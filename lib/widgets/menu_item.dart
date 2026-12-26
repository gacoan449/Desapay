import 'package:flutter/material.dart';

// Widget MenuItem untuk Grid Layanan Beranda
class MenuItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color badgeColor;
  final Color iconColor;
  final VoidCallback onTap;
  final String? imageUrl;
  final String? highlight;

  const MenuItem({
    super.key,
    required this.icon,
    required this.title,
    required this.badgeColor,
    required this.iconColor,
    required this.onTap,
    this.imageUrl,
    this.highlight,
  });

  @override
  Widget build(BuildContext context) {
    return CustomBounce(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [badgeColor, Color.lerp(badgeColor, iconColor, 0.16) ?? badgeColor],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: iconColor.withValues(alpha: 0.12)),
                  boxShadow: [
                    BoxShadow(
                      color: iconColor.withValues(alpha: 0.14),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: imageUrl != null && imageUrl!.startsWith('https://')
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      imageUrl!,
                      width: 28,
                      height: 28,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          Icon(icon, color: iconColor, size: 28),
                    ),
                  )
                  : Icon(icon, color: iconColor, size: 28),
              ),
              if (highlight != null && highlight!.isNotEmpty)
                Positioned(
                  top: -7,
                  right: -10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: highlight == 'HOT'
                          ? const Color(0xFFDC2626)
                          : highlight == 'PROMO'
                              ? const Color(0xFF7C3AED)
                              : const Color(0xFF0D9488),
                      borderRadius: BorderRadius.circular(100),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.16),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Text(highlight!, style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

// Widget CustomBounce Premium (Mendukung isDisabled)
class CustomBounce extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final bool isDisabled; // Parameter untuk menonaktifkan tombol

  const CustomBounce({
    super.key,
    required this.child,
    required this.onTap,
    this.isDisabled = false, // Default false agar tombol lain tidak mati
  });

  @override
  State<CustomBounce> createState() => _CustomBounceState();
}

class _CustomBounceState extends State<CustomBounce> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.95).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) {
        if (!widget.isDisabled) _controller.forward();
      },
      onTapUp: (_) {
        if (!widget.isDisabled) {
          _controller.reverse();
          widget.onTap();
        }
      },
      onTapCancel: () {
        if (!widget.isDisabled) _controller.reverse();
      },
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(
          scale: _scaleAnimation.value,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
