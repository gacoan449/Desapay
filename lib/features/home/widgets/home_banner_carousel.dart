import 'dart:async';

import 'package:flutter/material.dart';

import '../models/home_banner.dart';
import '../navigation/home_deep_link.dart';

class HomeBannerCarousel extends StatefulWidget {
  const HomeBannerCarousel({
    super.key,
    required this.banners,
  });

  final Stream<List<HomeBanner>> banners;

  @override
  State<HomeBannerCarousel> createState() => _HomeBannerCarouselState();
}

class _HomeBannerCarouselState extends State<HomeBannerCarousel> {
  late final PageController _controller;
  Timer? _timer;
  int _index = 0;
  int _retryKey = 0;
  List<HomeBanner> _items = HomeBannerDefaults.build();

  @override
  void initState() {
    super.initState();
    _controller = PageController(viewportFraction: 0.94);
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_controller.hasClients || _items.length < 2) return;
      _index = (_index + 1) % _items.length;
      _controller.animateToPage(
        _index,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<HomeBanner>>(
      key: ValueKey(_retryKey),
      stream: widget.banners,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          _items = snapshot.data!;
          if (_index >= _items.length) _index = 0;
        }
        if (_items.isEmpty && !snapshot.hasError) return const SizedBox.shrink();

        return Column(
          children: [
            if (snapshot.hasError)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Row(
                  children: [
                    const Expanded(child: Text('Banner gagal dimuat. Coba lagi.', style: TextStyle(fontSize: 12))),
                    TextButton(onPressed: () => setState(() => _retryKey++), child: const Text('Coba lagi')),
                  ],
                ),
              ),
            if (_items.isNotEmpty) SizedBox(
              height: 168,
              child: PageView.builder(
                controller: _controller,
                itemCount: _items.length,
                onPageChanged: (index) {
                  if (mounted) setState(() => _index = index);
                },
                itemBuilder: (context, index) {
                  final banner = _items[index];
                  return GestureDetector(
                    onTap: banner.target == null
                        ? null
                        : () => HomeDeepLink.open(context, banner.target!),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.15),
                            blurRadius: 18,
                            offset: const Offset(0, 9),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.network(
                              banner.imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [Color(0xFF1D4ED8), Color(0xFF0F766E)],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                ),
                              ),
                            ),
                            Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [Colors.black54, Colors.transparent, Colors.black26],
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                ),
                              ),
                            ),
                            Positioned(
                              left: 18,
                              top: 18,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.18),
                                  borderRadius: BorderRadius.circular(30),
                                  border: Border.all(color: Colors.white.withOpacity(0.20)),
                                ),
                                child: Text(
                                  banner.badge,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 18,
                              right: 20,
                              bottom: 17,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    banner.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    banner.subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_items.length, (index) {
                final active = index == _index;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: active ? 20 : 6,
                  height: 5,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: active ? const Color(0xFF0A55D6) : const Color(0xFF0A55D6).withOpacity(0.22),
                    borderRadius: BorderRadius.circular(10),
                  ),
                );
                }),
              ),
            ),
          ],
        );
      },
    );
  }
}
