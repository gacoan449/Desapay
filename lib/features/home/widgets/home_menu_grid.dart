import 'package:flutter/material.dart';

import '../../../services/firestore_service.dart';
import '../../../widgets/menu_item.dart';
import '../models/home_menu.dart';
import '../navigation/home_deep_link.dart';

class HomeMenuGrid extends StatefulWidget {
  static void invalidateCatalogCache() {
    _HomeMenuGridState._activeCategoriesCache = null;
  }

  const HomeMenuGrid({super.key, required this.menus, this.activeCategories});

  final Stream<List<HomeMenu>> menus;
  final Future<Set<String>>? activeCategories;

  @override
  State<HomeMenuGrid> createState() => _HomeMenuGridState();
}

class _HomeMenuGridState extends State<HomeMenuGrid> {
  static Future<Set<String>>? _activeCategoriesCache;
  int _retryKey = 0;

  Future<Set<String>> _activeCategories() {
    if (widget.activeCategories != null) return widget.activeCategories!;
    return _activeCategoriesCache ??= FirestoreService.ambilProdukAktif().then((products) {
      return products
          .where((product) =>
              product['active'] == true &&
              product['providerAvailable'] != false &&
              product['isTest'] != true)
          .map((product) => (product['category'] ?? '').toString().trim())
          .where((category) => category.isNotEmpty)
          .toSet();
    });
  }

  Future<void> _openMenu(BuildContext context, HomeMenu item) async {
    final opened = await HomeDeepLink.open(context, item.target);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Layanan ini belum aktif atau tujuan menu tidak valid.')),
      );
    }
  }

  void _retry() {
    setState(() {
      _retryKey++;
      _activeCategoriesCache = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Set<String>>(
      key: ValueKey('catalog-$_retryKey'),
      future: _activeCategories(),
      builder: (context, catalogSnapshot) {
        final catalogReady = catalogSnapshot.hasData && !catalogSnapshot.hasError;
        final activeCategories = catalogSnapshot.data ?? const <String>{};
        return StreamBuilder<List<HomeMenu>>(
          key: ValueKey('menus-$_retryKey'),
          stream: widget.menus,
          builder: (context, snapshot) {
            final items = snapshot.hasData && !snapshot.hasError
                ? snapshot.data!
                : HomeMenuDefaults.build();
            final visible = items.where((item) {
              if (!item.enabled) return false;
              return !catalogReady || homeMenuHasActiveCategory(item, activeCategories);
            }).toList()
              ..sort((a, b) => a.order.compareTo(b.order));

            if (visible.isEmpty &&
                !snapshot.hasError &&
                !catalogSnapshot.hasError) {
              return const SizedBox.shrink();
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (snapshot.hasError || catalogSnapshot.hasError)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            catalogSnapshot.hasError
                                ? 'Katalog layanan gagal diperiksa. Menu ditampilkan sementara.'
                                : 'Menu layanan gagal dimuat. Menampilkan menu bawaan.',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        TextButton(
                          onPressed: _retry,
                          child: const Text('Coba lagi'),
                        ),
                      ],
                    ),
                  ),
                if (visible.isNotEmpty)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale = MediaQuery.textScalerOf(context).scale(1);
                      final targetTileWidth = 88 * textScale.clamp(1.0, 1.6);
                      final columns = (constraints.maxWidth / targetTileWidth)
                          .floor()
                          .clamp(2, 4);
                      return GridView.count(
                    crossAxisCount: columns,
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
                        onTap: () => _openMenu(context, item),
                      );
                    }).toList(growable: false),
                      );
                    },
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
