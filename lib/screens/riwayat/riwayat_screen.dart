import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/warna.dart';
import '../../models/transaksi.dart';
import '../../services/riwayat_service.dart';

class RiwayatScreen extends StatefulWidget {
  const RiwayatScreen({super.key});

  @override
  State<RiwayatScreen> createState() => _RiwayatScreenState();
}

class _RiwayatScreenState extends State<RiwayatScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final RiwayatService _riwayatService = RiwayatService();
  final String _uid = FirebaseAuth.instance.currentUser?.uid ?? 'demo_uid';
  int _retryKey = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await FirebaseFirestore.instance
        .collection('transactions')
        .where('uid', isEqualTo: _uid)
        .get(const GetOptions(source: Source.server));
    if (mounted) setState(() => _retryKey++);
  }

  String _formatRupiah(int nominal) => NumberFormat.currency(
        locale: 'id_ID',
        symbol: 'Rp ',
        decimalDigits: 0,
      ).format(nominal);

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'sukses':
      case 'berhasil':
        return WarnaDesaPay.success;
      case 'pending':
      case 'menunggu':
        return WarnaDesaPay.warning;
      case 'gagal':
      default:
        return WarnaDesaPay.danger;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'sukses':
      case 'berhasil':
        return Icons.check_circle_rounded;
      case 'pending':
      case 'menunggu':
        return Icons.watch_later_rounded;
      case 'gagal':
      default:
        return Icons.cancel_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WarnaDesaPay.lightBg,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: WarnaDesaPay.primary,
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
        title: const Text(
          'Riwayat Transaksi',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, letterSpacing: 0.3),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            color: Colors.white,
            width: double.infinity,
            child: TabBar(
              controller: _tabController,
              indicatorColor: WarnaDesaPay.primary,
              indicatorWeight: 3,
              labelColor: WarnaDesaPay.primary,
              unselectedLabelColor: WarnaDesaPay.textSub,
              labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              tabs: const [
                Tab(text: 'Semua'),
                Tab(text: 'Berhasil'),
                Tab(text: 'Pending / Gagal'),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildDaftarRiwayat(filter: 'semua'),
          _buildDaftarRiwayat(filter: 'berhasil'),
          _buildDaftarRiwayat(filter: 'pending_gagal'),
        ],
      ),
    );
  }

  Widget _buildDaftarRiwayat({required String filter}) {
    return StreamBuilder<List<Transaksi>>(
      key: ValueKey('riwayat-$filter-$_retryKey'),
      stream: _riwayatService.streamRiwayatTransaksi(uid: _uid, filter: filter),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(color: WarnaDesaPay.primary));
        }

        if (snapshot.hasError) {
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 130),
                const Icon(Icons.cloud_off_rounded, size: 52, color: WarnaDesaPay.danger),
                const SizedBox(height: 12),
                const Center(child: Text('Riwayat transaksi gagal dimuat.')),
                Center(
                  child: TextButton.icon(
                    onPressed: () => setState(() => _retryKey++),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Coba lagi'),
                  ),
                ),
              ],
            ),
          );
        }

        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 130),
                Icon(Icons.receipt_long_rounded, size: 64,
                    color: WarnaDesaPay.textSub.withOpacity(0.3)),
                const SizedBox(height: 16),
                const Center(
                  child: Text(
                    'Belum ada riwayat transaksi',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600,
                        color: WarnaDesaPay.textSub),
                  ),
                ),
              ],
            ),
          );
        }

        final listTransaksi = snapshot.data!;
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            itemCount: listTransaksi.length,
            itemBuilder: (context, index) {
              final tx = listTransaksi[index];
              final status = tx.status.name;
              final statusColor = _getStatusColor(status);
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  leading: CircleAvatar(
                    backgroundColor: statusColor.withOpacity(0.08),
                    child: Icon(_getStatusIcon(status), color: statusColor, size: 22),
                  ),
                  title: Text(tx.namaProduk, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                  subtitle: Text('Tujuan: ${tx.nomorTujuan}\n${tx.tanggalFormatIndo}',
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  isThreeLine: true,
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(_formatRupiah(tx.hargaNominal),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 5),
                      Text(status.toUpperCase(),
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900,
                              color: statusColor)),
                    ],
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => TransaksiDetailScreen(transaksi: tx)),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class TransaksiDetailScreen extends StatelessWidget {
  const TransaksiDetailScreen({super.key, required this.transaksi});

  final Transaksi transaksi;

  String _shareText() => [
        'Struk Transaksi DesaPay',
        'Produk: ${transaksi.namaProduk}',
        'Nomor tujuan: ${transaksi.nomorTujuan}',
        'Nominal: ${transaksi.hargaFormatRupiah}',
        'Status: ${transaksi.status.name.toUpperCase()}',
        'Waktu: ${transaksi.tanggalFormatIndo}',
        'ID transaksi: ${transaksi.id ?? transaksi.refId}',
        if ((transaksi.serialNumber ?? '').isNotEmpty) 'SN: ${transaksi.serialNumber}',
      ].join('\n');

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _shareText()));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Detail transaksi disalin.')),
      );
    }
  }

  Future<void> _share(BuildContext context) async {
    await SharePlus.instance.share(
      ShareParams(
        text: _shareText(),
        subject: 'Struk Transaksi DesaPay',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = transaksi.status.name;
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Transaksi')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.receipt_long_rounded, size: 54, color: WarnaDesaPay.primary),
          const SizedBox(height: 12),
          Center(child: Text(transaksi.namaProduk,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
          const SizedBox(height: 20),
          _row('Nomor tujuan', transaksi.nomorTujuan),
          _row('Status', status.toUpperCase()),
          _row('Waktu', transaksi.tanggalFormatIndo),
          _row('ID transaksi', transaksi.id ?? transaksi.refId),
          _row('Kode produk', transaksi.kodeProduk),
          _row('Nominal', transaksi.hargaFormatRupiah),
          _row('Metode pembayaran', transaksi.metodePembayaran),
          if ((transaksi.serialNumber ?? '').isNotEmpty)
            _row('Serial Number (SN)', transaksi.serialNumber!),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _copy(context),
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Salin'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _share(context),
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('Bagikan'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label, style: const TextStyle(color: WarnaDesaPay.textSub))),
            const SizedBox(width: 12),
            Flexible(child: Text(value, textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w700))),
          ],
        ),
      );
}
