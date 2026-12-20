import 'package:flutter/material.dart';

import '../../../widgets/menu_item.dart';
import '../models/home_menu.dart';
import '../navigation/home_deep_link.dart';

class HomeMenuGrid extends StatefulWidget {
  const HomeMenuGrid({super.key, required this.menus});

  final Stream<List<HomeMenu>> menus;

  @override
  State<HomeMenuGrid> createState() => _HomeMenuGridState();
}

class _HomeMenuGridState extends State<HomeMenuGrid> {
  int _retryKey = 0;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<HomeMenu>>(
      key: ValueKey(_retryKey),
      stream: widget.menus,
      builder: (context, snapshot) {
        final items = snapshot.hasData && !snapshot.hasError
            ? snapshot.data!
            : HomeMenuDefaults.build();
        final visible = items.where((item) => item.enabled).toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        if (visible.isEmpty && !snapshot.hasError) {
          return const SizedBox.shrink();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (snapshot.hasError)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Menu layanan gagal dimuat. Menampilkan menu bawaan.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _retryKey++),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            if (visible.isNotEmpty)
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 22,
                crossAxisSpacing: 8,
                padding: EdgeInsets.zero,
                children: visible.map((item) {
                  return MenuItem(
                    icon: HomeMenuIconRegistry.resolve(item.iconKey),
                    title: item.title,
                    badgeColor: item.badgeColor,
                    iconColor: item.iconColor,
                    imageUrl: item.imageUrl,
                    onTap: () => HomeDeepLink.open(context, item.target),
                  );
                }).toList(growable: false),
              ),
          ],
        );
      },
    );
  }
}
