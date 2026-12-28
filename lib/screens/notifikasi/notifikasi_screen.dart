import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import '../belanjaku/belanjaku_home_screen.dart';
import '../../config/warna.dart';
import '../../services/hybrid_backend_service.dart';
import '../profil/keluhan_saya_screen.dart';

// Pembungkus Animasi Memantul (Micro-interaction) Premium
class CustomBounce extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const CustomBounce({super.key, required this.child, required this.onTap});

  @override
  State<CustomBounce> createState() => _CustomBounceState();
}

class _CustomBounceState extends State<CustomBounce> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
    );
    _scale = Tween<double>(begin: 1.0, end: 0.98).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _controller.forward(),
      onTapUp: (_) {
        _controller.reverse();
        widget.onTap();
      },
      onTapCancel: () => _controller.reverse(),
      child: ScaleTransition(
        scale: _scale,
        child: widget.child,
      ),
    );
  }
}

class NotifikasiScreen extends StatefulWidget {
  final int initialTab;

  const NotifikasiScreen({super.key, this.initialTab = 0});

  @override
  State<NotifikasiScreen> createState() => _NotifikasiScreenState();
}

class _NotifikasiScreenState extends State<NotifikasiScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  late Stream<List<Map<String, dynamic>>> _appNotificationsStream;

  @override
  void initState() {
    super.initState();
    _appNotificationsStream = _watchAppNotifications();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab < 0 ? 0 : (widget.initialTab > 2 ? 2 : widget.initialTab),
    );
  }

  /// Reads the inbox through PostgREST polling instead of Realtime.
  /// Firebase ID tokens in this project intentionally use the anon database
  /// role; Supabase Realtime requires a role claim and rejects these tokens.
  /// The table's RLS policy still validates Firebase issuer, audience and UID.
  Stream<List<Map<String, dynamic>>> _watchAppNotifications() async* {
    if (FirebaseAuth.instance.currentUser == null) {
      throw StateError('Silakan login untuk melihat Promo & Info.');
    }

    while (true) {
      final rows = await Supabase.instance.client
          .from('app_notifications')
          .select()
          .eq('visible_in_inbox', true)
          .order('created_at', ascending: false)
          .limit(50);

      yield rows
          .where((row) => const {'promo', 'pengumuman', 'voucher'}.contains(row['category']))
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

      await Future<void>.delayed(const Duration(seconds: 20));
    }
  }

  void _retryAppNotifications() {
    setState(() => _appNotificationsStream = _watchAppNotifications());
  }

  Widget _buildAppNotifications() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _appNotificationsStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: WarnaDesaPay.primary));
        if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_outlined, size: 36, color: Colors.orange),
          const SizedBox(height: 8),
          Text('Promo & Info gagal dimuat: ${snapshot.error}', textAlign: TextAlign.center),
          TextButton.icon(onPressed: _retryAppNotifications, icon: const Icon(Icons.refresh), label: const Text('Coba Lagi')),
        ])));
        final rows = snapshot.data ?? const <Map<String, dynamic>>[];
        if (rows.isEmpty) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.notifications_off_outlined, size: 42, color: Colors.grey.shade400),
          const SizedBox(height: 8),
          Text('Belum ada promo atau info terbaru', style: TextStyle(color: Colors.grey.shade600)),
          TextButton.icon(onPressed: _retryAppNotifications, icon: const Icon(Icons.refresh), label: const Text('Muat Ulang')),
        ]));
        return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final item = rows[index];
              final category = (item['category'] ?? 'pengumuman').toString();
              final title = (item['title'] ?? 'Info DesaPay').toString();
              final body = (item['body'] ?? '').toString();
              final date = DateTime.tryParse((item['created_at'] ?? '').toString());
              final time = date == null ? 'Baru saja' : DateFormat('dd MMM yyyy, HH:mm').format(date.toLocal());
              final icon = category == 'voucher' ? Icons.confirmation_number_rounded : category == 'promo' ? Icons.local_offer_rounded : Icons.campaign_rounded;
              final color = category == 'voucher' ? Colors.deepPurple : Colors.orange.shade700;
              return _NotifCard(icon: icon, color: color, title: title, subtitle: body, time: time, onTap: () {
                final route = (item['route_target'] ?? '').toString();
                if (route == 'belanjaku' || category == 'voucher' || category == 'promo') {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const BelanjakuHomeScreen()));
                } else {
                  showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(title: Text(title), content: SingleChildScrollView(child: Text(body)), actions: [
                    TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Tutup')),
                  ]));
                }
              });
            },
        );
      },
    );
  }
  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xffF8FAFC),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: WarnaDesaPay.primary,
        foregroundColor: Colors.white,
        title: const Text(
          "Notifikasi",
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, letterSpacing: 0.3),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            color: Colors.white,
            width: double.infinity,
            child: TabBar(
              controller: _tabController,
              indicatorColor: WarnaDesaPay.primary,
              labelColor: WarnaDesaPay.primary,
              unselectedLabelColor: Colors.grey.shade500,
              labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              tabs: const [
                Tab(text: "Aktivitas Transaksi"),
                Tab(text: "Promo & Info"),
                Tab(text: "Keluhan"),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        physics: const BouncingScrollPhysics(),
        children: [
          // TAB 1: AKTIVITAS TRANSAKSI (Membaca koleksi 'notifikasi' jenis transaksi dari Firestore)
          _buildStreamTransactionNotifications(),

          // TAB 2: PROMO & INFO (Membaca koleksi 'notifikasi' jenis info/promo dari Firestore)
          _buildPromoAndAnnouncements(),

          // TAB 3: Balasan dan pembaruan tiket bantuan.
          _buildStreamNotifikasi(kategori: 'keluhan'),
        ],
      ),
    );
  }

  Widget _buildPushRegistrationWarning() {
    return ValueListenableBuilder<String>(
      valueListenable: HybridBackendService.registrationStatus,
      builder: (context, status, _) {
        if (!status.startsWith('error:')) return const SizedBox.shrink();
        final code = status.substring('error:'.length);
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.notifications_paused_outlined, color: Colors.orange.shade800, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Notifikasi push belum aktif ($code).',
                  style: TextStyle(fontSize: 12, color: Colors.orange.shade900),
                ),
              ),
              TextButton(
                onPressed: () => HybridBackendService.registerCurrentDevice(force: true),
                child: const Text('Coba Lagi'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPromoAndAnnouncements() => Column(
        children: [
          _buildPushRegistrationWarning(),
          Expanded(child: _buildAppNotifications()),
        ],
      );

  Widget _buildStreamAnnouncements() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('announcements')
          .where('active', isEqualTo: true)
          .orderBy('createdAt', descending: true)
          .limit(50)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Pengumuman gagal dimuat: ${snapshot.error}', textAlign: TextAlign.center), TextButton.icon(onPressed: () => setState(() {}), icon: const Icon(Icons.refresh), label: const Text('Coba Lagi'))]));
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(color: WarnaDesaPay.primary));
        }
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return Center(
            child: Text(
              'Belum ada pengumuman aktif.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final data = docs[index].data();
            final title = (data['title'] ?? 'Pengumuman DesaPay').toString();
            final message = (data['message'] ?? '').toString();
            final createdAt = data['createdAt'];
            final time = createdAt is Timestamp
                ? DateFormat('dd MMM yyyy, HH:mm').format(createdAt.toDate())
                : 'Baru saja';
            return _NotifCard(
              icon: Icons.campaign_rounded,
              color: Colors.blue.shade700,
              title: title,
              subtitle: message,
              time: time,
              onTap: () => showDialog<void>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: Text(title),
                  content: SingleChildScrollView(child: Text(message)),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Tutup'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildStreamTransactionNotifications() {
    final uid = _currentUser?.uid ?? '';
    if (uid.isEmpty) {
      return const Center(child: Text('Silakan login untuk melihat aktivitas.'));
    }

    // Sumber notifikasi transaksi yang benar adalah koleksi 'notifikasi'
    // (ditulis oleh functions/notificationBridge.js), bukan 'notifications'.
    // Filter hanya berdasarkan uid agar tidak membutuhkan composite index.
    // Urutan dan kategori diproses lokal setelah data milik pengguna dibaca.
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('notifikasi')
          .where('uid', isEqualTo: uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Aktivitas transaksi gagal dimuat. Periksa koneksi lalu coba lagi.',
                    textAlign: TextAlign.center),
                TextButton.icon(
                  onPressed: () => setState(() {}),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Coba Lagi'),
                ),
              ],
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: WarnaDesaPay.primary));
        }

        final docs = (snapshot.data?.docs ?? [])
            .where((doc) => doc.data()['tipe'] == 'transaksi')
            .toList()
          ..sort((a, b) {
            final av = a.data()['timestamp'];
            final bv = b.data()['timestamp'];
            final at = av is Timestamp ? av.millisecondsSinceEpoch : 0;
            final bt = bv is Timestamp ? bv.millisecondsSinceEpoch : 0;
            return bt.compareTo(at);
          });

        if (docs.isEmpty) {
          return Center(
            child: Text('Belum ada riwayat aktivitas transaksi',
                style: TextStyle(color: Colors.grey.shade600)),
          );
        }

        return ListView.builder(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final data = docs[index].data();
            final status = (data['status'] ?? 'info').toString().toLowerCase();
            final success = status == 'success' || status == 'sukses';
            final failed = status == 'failed' || status == 'failure' || status == 'gagal';
            final icon = success
                ? Icons.check_circle_rounded
                : failed ? Icons.cancel_rounded : Icons.info_rounded;
            final color = success
                ? Colors.green.shade600
                : failed ? Colors.red.shade600 : Colors.blue.shade600;
            final createdAt = data['timestamp'];
            final time = createdAt is Timestamp
                ? DateFormat('dd MMM yyyy, HH:mm').format(createdAt.toDate())
                : 'Baru saja';
            final title = (data['judul'] ?? 'Notifikasi transaksi').toString();
            final body = (data['pesan'] ?? '').toString();

            return _NotifCard(
              icon: icon,
              color: color,
              title: title,
              subtitle: body,
              time: time,
              onTap: () => showDialog<void>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: Text(title),
                  content: SingleChildScrollView(child: Text(body)),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Tutup'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildStreamNotifikasi({required String kategori}) {
    final uid = _currentUser?.uid ?? '';
    if (uid.isEmpty) {
      return const Center(child: Text('Silakan login untuk melihat notifikasi.'));
    }

    // Notifikasi balasan keluhan dibuat dengan uid pemilik oleh csFunctions.js.
    // Query uid tunggal memakai single-field index; filter kategori dan sorting
    // dilakukan lokal agar tidak memerlukan composite index yang belum terpasang.
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('notifikasi')
          .where('uid', isEqualTo: uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Notifikasi keluhan gagal dimuat. Periksa koneksi lalu coba lagi.',
                    textAlign: TextAlign.center),
                TextButton.icon(
                  onPressed: () => setState(() {}),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Coba Lagi'),
                ),
              ],
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: WarnaDesaPay.primary));
        }

        final docs = (snapshot.data?.docs ?? [])
            .where((doc) => doc.data()['tipe'] == kategori)
            .toList()
          ..sort((a, b) {
            final av = a.data()['timestamp'];
            final bv = b.data()['timestamp'];
            final at = av is Timestamp ? av.millisecondsSinceEpoch : 0;
            final bt = bv is Timestamp ? bv.millisecondsSinceEpoch : 0;
            return bt.compareTo(at);
          });

        if (docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.notifications_off_outlined, size: 64, color: Colors.grey.shade400),
                const SizedBox(height: 16),
                Text(
                  kategori == 'keluhan' ? 'Belum ada pembaruan keluhan' : 'Belum ada notifikasi',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final data = docs[index].data();
            final title = (data['judul'] ?? 'Notifikasi').toString();
            final subtitle = (data['pesan'] ?? '').toString();
            final status = (data['status'] ?? 'baru').toString().toLowerCase();
            final timestamp = data['timestamp'];
            final time = timestamp is Timestamp
                ? DateFormat('dd MMM yyyy, HH:mm').format(timestamp.toDate())
                : 'Baru saja';

            final isSuccess = status == 'sukses' || status == 'success';
            final color = isSuccess ? Colors.green.shade600 : Colors.blue.shade600;
            final icon = isSuccess ? Icons.check_circle_rounded : Icons.support_agent_rounded;

            return _NotifCard(
              icon: icon,
              color: color,
              title: title,
              subtitle: subtitle,
              time: time,
              onTap: () {
                if (kategori == 'keluhan') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const KeluhanSayaScreen()),
                  );
                }
              },
            );
          },
        );
      },
    );
  }
}

class _NotifCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String time;
  final VoidCallback onTap;

  const _NotifCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.time,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      child: CustomBounce(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.02),
                blurRadius: 10,
                offset: const Offset(0, 4),
              )
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: color, width: 5),
                ),
              ),
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: color, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black87),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              time,
                              style: TextStyle(fontSize: 11, color: Colors.grey.shade400, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.3),
                        ),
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
  }
}
