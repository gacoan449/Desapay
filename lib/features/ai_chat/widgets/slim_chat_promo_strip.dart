import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../home/models/home_banner.dart';
import '../../home/navigation/home_deep_link.dart';

const _promoInk = Color(0xFF17365D);

class SlimChatPromoStrip extends StatefulWidget {
  const SlimChatPromoStrip({super.key, required this.banners});

  final Stream<List<HomeBanner>> banners;

  @override
  State<SlimChatPromoStrip> createState() => _SlimChatPromoStripState();
}

class _SlimChatPromoStripState extends State<SlimChatPromoStrip> {
  final Set<String> _dismissed = <String>{};
  List<HomeBanner> _items = const [];
  int _index = 0;
  late final Timer _slideTimer;

  List<HomeBanner> get _visibleItems =>
      _items.where((item) => !_dismissed.contains(item.id)).toList();

  @override
  void initState() {
    super.initState();
    _slideTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || _visibleItems.length < 2) return;
      setState(() => _index = (_index + 1) % _visibleItems.length);
    });
  }

  @override
  void dispose() {
    _slideTimer.cancel();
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
        final badge = banner.badge.toLowerCase().contains('iklan')
            ? 'IKLAN'
            : 'PROMO';

        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: banner.target == null || banner.target!.trim().isEmpty
                  ? null
                  : () => _open(banner),
              child: Ink(
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEAF4FF), Color(0xFFF4F8FF), Color(0xFFE8F7F7)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(color: const Color(0xFFDCEBFA)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF3978B8).withOpacity(.07),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(.82),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          color: Color(0xFF2468A8),
                          fontSize: 8,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .45,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        banner.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _promoInk,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Text(
                      'Lihat',
                      style: TextStyle(
                        color: Color(0xFF1767B7),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(Icons.arrow_forward_rounded,
                        size: 14, color: Color(0xFF1767B7)),
                    IconButton(
                      tooltip: 'Tutup promo sementara',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      constraints: const BoxConstraints(minWidth: 34, minHeight: 40),
                      onPressed: () {
                        setState(() {
                          _dismissed.add(banner.id);
                          _index = 0;
                        });
                      },
                      icon: const Icon(Icons.close_rounded,
                          size: 16, color: Color(0xFF73869B)),
                    ),
                    const SizedBox(width: 3),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
