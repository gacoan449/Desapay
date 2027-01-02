import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../home/models/home_banner.dart';
import '../../home/navigation/home_deep_link.dart';
import '../../ai_engine/theme/sahabat_theme_tokens.dart';

const _promoInk = Color(0xFF17365D);

class SlimChatPromoStrip extends StatefulWidget {
  const SlimChatPromoStrip({super.key, required this.banners, this.visible = true});

  final Stream<List<HomeBanner>> banners;
  final bool visible;

  @override
  State<SlimChatPromoStrip> createState() => _SlimChatPromoStripState();
}

class _SlimChatPromoStripState extends State<SlimChatPromoStrip> {
  final Set<String> _dismissed = <String>{};
  List<HomeBanner> _items = const [];
  int _index = 0;
  Timer? _slideTimer;

  void _syncTimer() {
    if (!widget.visible) {
      _slideTimer?.cancel();
      _slideTimer = null;
      return;
    }
    _slideTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || _visibleItems.length < 2) return;
      setState(() => _index = (_index + 1) % _visibleItems.length);
    });
  }

  List<HomeBanner> get _visibleItems =>
      _items.where((item) => !_dismissed.contains(item.id)).toList();

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant SlimChatPromoStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) _syncTimer();
  }

  @override
  void dispose() {
    _slideTimer?.cancel();
    super.dispose();
  }

  Future<void> _open(HomeBanner banner) async {
    final target = (banner.target ?? '').trim();
    if (target.isEmpty) return;

    final directUri = Uri.tryParse(target);
    if (directUri != null &&
        const {'http', 'https'}.contains(directUri.scheme.toLowerCase()) &&
        directUri.host.isNotEmpty &&
        directUri.userInfo.isEmpty) {
      final opened = await launchUrl(
        directUri,
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tautan belum bisa dibuka.')),
        );
      }
      return;
    }

    final opened = await HomeDeepLink.open(context, target);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tujuan banner belum tersedia.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    final tokens = SahabatThemeTokens.of(context);
    return StreamBuilder<List<HomeBanner>>(
      stream: widget.banners,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          _items = snapshot.data!;
          if (_index >= _visibleItems.length) _index = 0;
        }
        final visible = _visibleItems;
        if (visible.isEmpty) return const SizedBox.shrink();

        final banner = visible[_index < visible.length ? _index : 0];
        final isIklan = banner.badge.toLowerCase().contains('iklan');
        final badge = isIklan
            ? 'IKLAN'
            : (banner.badge.toLowerCase().contains('voucher')
                ? 'VOUCHER'
                : 'PROMO');

        final gradColors = isIklan
            ? const [Color(0xFF1D4ED8), Color(0xFF2563EB), Color(0xFF0EA5E9)]
            : const [Color(0xFFEE4D2D), Color(0xFFFF6B35), Color(0xFFFF8C42)];
        final badgeTextColor = isIklan
            ? const Color(0xFF1D4ED8)
            : const Color(0xFFEE4D2D);
        final shadowColor = isIklan
            ? const Color(0xFF2563EB)
            : const Color(0xFFEE4D2D);

        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: banner.target == null || banner.target!.trim().isEmpty
                  ? null
                  : () => _open(banner),
              child: Container(
                height: 58,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    colors: gradColors,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: shadowColor.withOpacity(0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    children: [
                      // Glossy top sheen highlight
                      Positioned(
                        top: -18,
                        left: -10,
                        right: -10,
                        height: 44,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                tokens.chipActiveText.withOpacity(0.32),
                                tokens.chipActiveText.withOpacity(0.05),
                              ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                            borderRadius: BorderRadius.circular(40),
                          ),
                        ),
                      ),
                      // Decorative soft circle glow on right
                      Positioned(
                        right: -12,
                        bottom: -16,
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: tokens.chipActiveText.withOpacity(0.14),
                          ),
                        ),
                      ),
                      // Left ticket notch cutout
                      Positioned(
                        left: -6,
                        top: 22,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: const BoxDecoration(
                            color: tokens.chipActiveText,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      // Right ticket notch cutout
                      Positioned(
                        right: -6,
                        top: 22,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: const BoxDecoration(
                            color: tokens.chipActiveText,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      // Foreground content
                      Center(
                        child: Row(
                          children: [
                            const SizedBox(width: 14),
                            // Voucher icon circle
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: tokens.chipActiveText.withOpacity(0.22),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: tokens.chipActiveText.withOpacity(0.45),
                                ),
                              ),
                              child: Icon(
                                isIklan
                                    ? Icons.campaign_rounded
                                    : Icons.confirmation_number_rounded,
                                size: 17,
                                color: tokens.chipActiveText,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.chipActiveText,
                                          borderRadius: BorderRadius.circular(5),
                                        ),
                                        child: Text(
                                          badge,
                                          style: TextStyle(
                                            color: badgeTextColor,
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        isIklan
                                            ? 'Info Resmi DesaPay'
                                            : 'Voucher Spesial',
                                        style: TextStyle(
                                          color: tokens.chipActiveText.withOpacity(0.9),
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    banner.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: tokens.chipActiveText,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      shadows: [
                                        Shadow(
                                          color: tokens.textPrimary.withOpacity(0.26),
                                          blurRadius: 2,
                                          offset: Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            // Glossy white CTA pill
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.chipActiveText,
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: [
                                  BoxShadow(
                                    color: tokens.textPrimary.withOpacity(0.12),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    isIklan ? 'Lihat' : 'Klaim',
                                    style: TextStyle(
                                      color: badgeTextColor,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 12,
                                    color: badgeTextColor,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Tutup promo sementara',
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 34,
                              ),
                              onPressed: () {
                                setState(() {
                                  _dismissed.add(banner.id);
                                  _index = 0;
                                });
                              },
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 15,
                                color: tokens.chipActiveText,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
