import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'admin_orders_screen.dart';
import 'admin_products_screen.dart';
import 'admin_regions_screen.dart';
import '../../../admin/admin_belanjaku_layout_page.dart';
import 'admin_vouchers_screen.dart';

class BelanjakuAdminDashboardScreen extends StatelessWidget {
  const BelanjakuAdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Belanjaku'),
        actions: [
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('settings').doc('belanjaku').snapshots(),
            builder: (context, releaseSnap) {
              final released = releaseSnap.data?.data()?['releaseEnabled'] == true;
              if (released) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Rilis Belanjaku',
                icon: const Icon(Icons.rocket_launch_outlined),
                onPressed: () async {
                  final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
                    title: const Text('Rilis Belanjaku?'),
                    content: const Text('Pelanggan dapat mulai membuat pesanan. Pastikan katalog, wilayah, ongkir, stok, dan backend sudah diuji.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Belum')),
                      ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Rilis sekarang')),
                    ],
                  ));
                  if (confirmed != true || !context.mounted) return;
                  try {
                    await FirebaseFunctions.instanceFor(region: 'asia-southeast2').httpsCallable('belanjakuSetRelease').call({'enabled': true});
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Belanjaku berhasil dirilis. Tombol rilis akan disembunyikan.')));
                  } on FirebaseFunctionsException catch (e) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Rilis gagal.')));
                  } catch (e) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Rilis gagal: $e')));
                  }
                },
              );
            },
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              final Widget page = value == 'products'
                  ? const BelanjakuAdminProductsScreen()
                  : value == 'regions'
                      ? const BelanjakuAdminRegionsScreen()
                      : value == 'vouchers'
                          ? const BelanjakuAdminVouchersScreen()
                          : value == 'storefront'
                              ? Scaffold(
                                  appBar: AppBar(title: const Text('Builder Layout Belanjaku')),
                                  body: const AdminBelanjakuLayoutPage(),
                                )
                              : const BelanjakuAdminOrdersScreen();
              Navigator.push(context, MaterialPageRoute(builder: (_) => page));
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'products', child: Text('Kelola Produk')),
              PopupMenuItem(value: 'vouchers', child: Text('Voucher & Diskon')),
              PopupMenuItem(value: 'storefront', child: Text('Builder Layout (Draft)')),
              PopupMenuItem(value: 'regions', child: Text('Wilayah Layanan')),
              PopupMenuItem(value: 'orders', child: Text('Pesanan')),
            ],
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection('belanjaku_product_interests').snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text('Statistik minat tidak dapat dimuat. Pastikan akun admin memiliki akses.'));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snap.data!.docs;
          final users = docs.map((d) => d.data()['uid']).whereType<String>().toSet().length;
          final products = docs.map((d) => d.data()['productId']).whereType<String>().toSet().length;
          final areas = <String, int>{};
          for (final doc in docs) {
            final name = doc.data()['areaName'] as String? ?? 'Belum diketahui';
            areas[name] = (areas[name] ?? 0) + 1;
          }
          final entries = areas.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Ringkasan minat', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: _Metric(label: 'Catatan minat', value: docs.length.toString(), icon: Icons.favorite_outline)),
                const SizedBox(width: 10),
                Expanded(child: _Metric(label: 'Pengguna unik', value: users.toString(), icon: Icons.people_outline)),
              ]),
              const SizedBox(height: 10),
              _Metric(label: 'Produk diminati', value: products.toString(), icon: Icons.inventory_2_outlined),
              const SizedBox(height: 20),
              const Text('Minat berdasarkan wilayah', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              if (entries.isEmpty) const Padding(padding: EdgeInsets.only(top: 12), child: Text('Belum ada minat tercatat.')),
              ...entries.map((e) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.location_on_outlined, color: Color(0xFF0866D9)),
                title: Text(e.key),
                trailing: Text(e.value.toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
              )),
              const SizedBox(height: 12),
              const Text('Data ini menghitung catatan minat, bukan klik katalog. Analitik klik dan pengunjung unik perlu event tracking terpisah.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            ],
          );
        },
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE6EDF5))),
    child: Row(children: [
      Icon(icon, color: const Color(0xFF0866D9), size: 26),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
      ])),
    ]),
  );
}
