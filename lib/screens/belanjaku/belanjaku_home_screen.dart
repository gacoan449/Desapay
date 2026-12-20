import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../models/belanjaku/product_model.dart';
import '../../features/home/repositories/belanjaku_layout_repository.dart';
import '../../services/belanjaku/cart_service.dart';
import '../../services/belanjaku/product_service.dart';
import '../../widgets/belanjaku/category_tile.dart';
import '../../widgets/belanjaku/product_card.dart';
import 'cart_screen.dart';
import 'product_detail_screen.dart';
import 'product_list_screen.dart';

class BelanjakuHomeScreen extends StatefulWidget {
  const BelanjakuHomeScreen({super.key, this.previewLayout});

  /// In-memory layout used only by the admin preview; null keeps live Firestore behavior.
  final Map<String, dynamic>? previewLayout;

  @override
  State<BelanjakuHomeScreen> createState() => _BelanjakuHomeScreenState();
}

class _BelanjakuHomeScreenState extends State<BelanjakuHomeScreen> {
  final search = TextEditingController();
  final products = BelanjakuProductService();
  final _layoutRepository = BelanjakuLayoutRepository();
  late Stream<Map<String, dynamic>> _layoutStream;

  @override
  void initState() {
    super.initState();
    _layoutStream = widget.previewLayout == null
        ? _layoutRepository.watchLayout().asBroadcastStream()
        : Stream.value(widget.previewLayout!).asBroadcastStream();
  }

  @override
  void didUpdateWidget(covariant BelanjakuHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.previewLayout, widget.previewLayout)) {
      _layoutStream = widget.previewLayout == null
          ? _layoutRepository.watchLayout().asBroadcastStream()
          : Stream.value(widget.previewLayout!).asBroadcastStream();
    }
  }
  String query = '';
  int _retryKey = 0;

  static const _defaultSections = [
    'banner',
    'categories',
    'vouchers',
    'products',
  ];

  void _changed() {
    if (mounted) setState(() {});
  }

  void _category(String category) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BelanjakuProductListScreen(
          category: category,
          onCartChanged: _changed,
        ),
      ),
    );
  }

  Color _color(dynamic value, Color fallback) {
    if (value is! String) return fallback;
    final hex = value.trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return fallback;
    return Color(int.parse('FF$hex', radix: 16));
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF5F8FC),
        appBar: AppBar(
          title: const Text('Belanjaku'),
          flexibleSpace: StreamBuilder<Map<String, dynamic>>(
            key: ValueKey('appbar-layout-$_retryKey'),
            stream: _layoutStream,
            builder: (context, snapshot) {
              final layout = snapshot.data ?? BelanjakuLayoutRepository.defaults();
              return Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      _color(layout['primaryColor'], const Color(0xFF0756D8)),
                      _color(layout['accentColor'], const Color(0xFF0798EA)),
                    ],
                  ),
                ),
              );
            },
          ),
          actions: [
            IconButton(
              tooltip: 'Keranjang',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BelanjakuCartScreen(onCartChanged: _changed),
                ),
              ),
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.shopping_cart_outlined),
                  if (BelanjakuCartService.instance.itemCount > 0)
                    Positioned(
                      right: -7,
                      top: -7,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                          color: Color(0xFFFF4D4F),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          BelanjakuCartService.instance.itemCount.toString(),
                          style: const TextStyle(
                            fontSize: 9,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        body: StreamBuilder<Map<String, dynamic>>(
          key: ValueKey('body-layout-$_retryKey'),
          stream: _layoutStream,
          builder: (context, settingsSnapshot) {
            final layout = settingsSnapshot.data ?? BelanjakuLayoutRepository.defaults();
            final storedSections =
                (layout['sections'] as List?)?.whereType<String>().toList();
            final sections = [
              ...?storedSections?.where(_defaultSections.contains),
              ..._defaultSections
                  .where((section) => !(storedSections ?? []).contains(section)),
            ];
            final enabled =
                (layout['enabledSections'] as List?)?.whereType<String>().toSet() ??
                    _defaultSections.toSet();
            final primary =
                _color(layout['primaryColor'], const Color(0xFF0756D8));
            final accent =
                _color(layout['accentColor'], const Color(0xFF0798EA));
            final bannerTitle = layout['bannerTitle'] as String? ??
                'Belanja mudah langsung di aplikasi';
            final bannerSubtitle = layout['bannerSubtitle'] as String? ??
                'Sayur segar, frozen food, sembako, dan kebutuhan rumah tangga lainnya.';

            return StreamBuilder<List<BelanjakuProduct>>(
              key: ValueKey('products-$_retryKey'),
              stream: products.watchActiveProducts(),
              builder: (context, snapshot) {
                final productList = (snapshot.data ?? const <BelanjakuProduct>[])
                    .where((product) =>
                        query.isEmpty ||
                        product.name.toLowerCase().contains(query.toLowerCase()) ||
                        product.category
                            .toLowerCase()
                            .contains(query.toLowerCase()))
                    .toList();
                return ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (settingsSnapshot.hasError)
                      _retryNotice('Pengaturan Belanjaku gagal dimuat. Menampilkan tampilan bawaan.'),
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [primary, accent]),
                      ),
                      child: TextField(
                        controller: search,
                        onChanged: (value) => setState(() => query = value),
                        decoration: InputDecoration(
                          hintText: 'Cari produk: ayam, sayur, nugget...',
                          prefixIcon: const Icon(
                            Icons.search,
                            color: Color(0xFF7C8EA5),
                          ),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 0),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(30),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    ...sections
                        .where(enabled.contains)
                        .map((section) => switch (section) {
                              'banner' => _banner(bannerTitle, bannerSubtitle,
                                  primary, accent),
                              'categories' => _categories(),
                              'vouchers' => _vouchers(primary, accent),
                              'products' => _products(snapshot, productList),
                              _ => const SizedBox.shrink(),
                            }),
                  ],
                );
              },
            );
          },
        ),
      );

  Widget _retryNotice(String message) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(
          children: [
            Expanded(child: Text(message, style: const TextStyle(fontSize: 12))),
            TextButton(onPressed: () => setState(() => _retryKey++), child: const Text('Coba lagi')),
          ],
        ),
      );

  Widget _banner(
    String title,
    String subtitle,
    Color primary,
    Color accent,
  ) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Container(
          height: 132,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(colors: [primary, accent]),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  height: 1.3,
                ),
              ),
              const Spacer(),
              const Text(
                'PILIH PRODUK FAVORITMU',
                style: TextStyle(
                  color: Color(0xFFD4FFE7),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      );

  Widget _categories() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
            child: Text(
              'Kategori',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
          SizedBox(
            height: 110,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                BelanjakuCategoryTile(
                  label: 'Sayur & Buah',
                  icon: Icons.eco_outlined,
                  onTap: () => _category('Sayuran & Buah'),
                ),
                BelanjakuCategoryTile(
                  label: 'Frozen Food',
                  icon: Icons.ac_unit,
                  onTap: () => _category('Frozen Food'),
                ),
                BelanjakuCategoryTile(
                  label: 'Sembako',
                  icon: Icons.rice_bowl_outlined,
                  onTap: () => _category('Sembako'),
                ),
                BelanjakuCategoryTile(
                  label: 'Daging & Ayam',
                  icon: Icons.set_meal_outlined,
                  onTap: () => _category('Daging & Ayam'),
                ),
                BelanjakuCategoryTile(
                  label: 'Minuman',
                  icon: Icons.local_drink_outlined,
                  onTap: () => _category('Minuman'),
                ),
                BelanjakuCategoryTile(
                  label: 'Lainnya',
                  icon: Icons.more_horiz,
                  onTap: () => _category('Lainnya'),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _products(
    AsyncSnapshot<List<BelanjakuProduct>> snapshot,
    List<BelanjakuProduct> list,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Produk Belanjaku',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: () => _category('Semua'),
                  child: const Text('Lihat semua'),
                ),
              ],
            ),
          ),
          if (snapshot.hasError)
            _retryNotice('Katalog belum dapat dimuat. Periksa koneksi atau coba lagi.'),
          if (!snapshot.hasError && !snapshot.hasData)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (snapshot.hasData && list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(22),
              child: Text(
                'Produk akan ditampilkan setelah admin mengaktifkan katalog.',
                textAlign: TextAlign.center,
              ),
            ),
          if (list.isNotEmpty)
            SizedBox(
              height: 270,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final product = list[index];
                  return BelanjakuProductCard(
                    product: product,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => BelanjakuProductDetailScreen(
                          product: product,
                          onCartChanged: _changed,
                        ),
                      ),
                    ),
                    onAdd: product.isAvailable
                        ? () {
                            BelanjakuCartService.instance.add(product);
                            _changed();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Ditambahkan ke keranjang'),
                              ),
                            );
                          }
                        : null,
                  );
                },
              ),
            ),
        ],
      );

  Widget _vouchers(Color primary, Color accent) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('belanjaku_vouchers')
            .where('isActive', isEqualTo: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _retryNotice('Voucher Belanjaku gagal dimuat.');
          }
          if (!snapshot.hasData) return const SizedBox.shrink();
          final now = DateTime.now();
          final vouchers = snapshot.data!.docs.where((doc) {
            final data = doc.data();
            final start = (data['startsAt'] as Timestamp?)?.toDate();
            final end = (data['endsAt'] as Timestamp?)?.toDate();
            final limit = data['usageLimit'] as int? ?? 0;
            final used = data['usedCount'] as int? ?? 0;
            return (start == null || !now.isBefore(start)) &&
                (end == null || !now.isAfter(end)) &&
                used < limit;
          }).toList()
            ..sort((a, b) => a.id.compareTo(b.id));
          if (vouchers.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
                child: Text(
                  'Voucher spesial',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  itemCount: vouchers.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final voucher = vouchers[index];
                    final data = voucher.data();
                    final percent = data['discountType'] == 'PERCENT';
                    final amount = data['value'] ?? 0;
                    return Container(
                      width: 250,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: LinearGradient(colors: [primary, accent]),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            percent ? 'Diskon $amount%' : 'Potongan Rp $amount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Kode ${voucher.id} • Min. Rp ${data['minSubtotal'] ?? 0}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      );
}
