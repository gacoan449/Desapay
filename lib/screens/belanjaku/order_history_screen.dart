import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class BelanjakuOrderHistoryScreen extends StatelessWidget {
  const BelanjakuOrderHistoryScreen({super.key});

  String _rupiah(Object? value) {
    final amount = value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
    return NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0).format(amount);
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Pesanan Saya')),
      body: user == null
          ? const Center(child: Text('Silakan masuk ke DesaPay.'))
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('belanjaku_orders')
                  .where('uid', isEqualTo: user.uid)
                  .orderBy('createdAt', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Riwayat pesanan belum dapat dimuat.'),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: () => Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const BelanjakuOrderHistoryScreen(),
                            ),
                          ),
                          child: const Text('Coba lagi'),
                        ),
                      ],
                    ),
                  );
                }
                if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final docs = snapshot.data?.docs ?? const [];
                if (docs.isEmpty) {
                  return const Center(child: Text('Belum ada pesanan Belanjaku.'));
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    await FirebaseFirestore.instance
                        .collection('belanjaku_orders')
                        .where('uid', isEqualTo: user.uid)
                        .orderBy('createdAt', descending: true)
                        .get(const GetOptions(source: Source.server));
                  },
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(12),
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data();
                      final status = (data['status'] ?? 'Menunggu').toString();
                      final itemCount = data['itemCount'] is num
                          ? (data['itemCount'] as num).toInt()
                          : (data['items'] is List ? (data['items'] as List).length : 0);
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.receipt_long, color: Color(0xFF0866D9)),
                          title: Text('Pesanan #${doc.id}'),
                          subtitle: Text('$status • $itemCount item'),
                          trailing: Text(
                            _rupiah(data['total']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => BelanjakuOrderDetailScreen(
                                orderId: doc.id,
                                data: data,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
    );
  }
}

class BelanjakuOrderDetailScreen extends StatelessWidget {
  const BelanjakuOrderDetailScreen({
    super.key,
    required this.orderId,
    required this.data,
  });

  final String orderId;
  final Map<String, dynamic> data;

  String _rupiah(Object? value) {
    final amount = value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
    return NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0).format(amount);
  }

  String _date(Object? value) {
    final date = value is Timestamp
        ? value.toDate()
        : value is DateTime
            ? value
            : null;
    return date == null ? '-' : DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final items = data['items'] is List ? data['items'] as List : const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Pesanan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Pesanan #$orderId', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          _detail('Status', (data['status'] ?? 'Menunggu').toString()),
          _detail('Waktu pesanan', _date(data['createdAt'])),
          _detail('Metode pembayaran', (data['paymentMethod'] ?? '-').toString()),
          _detail('Alamat', (data['address'] ?? '-').toString()),
          _detail('Nomor HP', (data['phone'] ?? '-').toString()),
          const Divider(height: 28),
          const Text('Item pesanan', style: TextStyle(fontWeight: FontWeight.w800)),
          if (items.isEmpty) const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Rincian item tidak tersedia pada data pesanan ini.'),
          ),
          for (final item in items)
            if (item is Map)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text((item['name'] ?? item['productName'] ?? item['productId'] ?? 'Produk').toString()),
                subtitle: Text('Jumlah: ${item['quantity'] ?? 1}'),
                trailing: Text(_rupiah(item['lineTotal'] ?? item['subtotal'] ?? item['price'])),
              ),
          const Divider(height: 28),
          _detail('Subtotal', _rupiah(data['subtotal'])),
          _detail('Diskon', _rupiah(data['discount'])),
          _detail('Ongkir', _rupiah(data['shippingFee'])),
          _detail('Total', _rupiah(data['total']), bold: true),
        ],
      ),
    );
  }

  Widget _detail(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: TextStyle(fontWeight: bold ? FontWeight.w900 : FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}
