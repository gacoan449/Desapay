import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../config/warna.dart';
import '../../widgets/menu_item.dart';
import '../ppob/ppob_generic_screen.dart';
import '../pascabayar/pascabayar_screen.dart';
import '../pulsa/pulsa_screen.dart';

class DataLayanan {
  final IconData icon;
  final String title;
  final Color color;
  final Widget? target;
  final String? pesan;
  final String? logoDomain;

  const DataLayanan({
    required this.icon,
    required this.title,
    required this.color,
    this.target,
    this.pesan,
    this.logoDomain,
  });
}

class LayananScreen extends StatefulWidget {
  const LayananScreen({super.key});

  @override
  State<LayananScreen> createState() => _LayananScreenState();
}

class _LayananScreenState extends State<LayananScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _keyKategori1 = GlobalKey();
  final GlobalKey _keyKategori2 = GlobalKey();
  final GlobalKey _keyKategori3 = GlobalKey();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToSection(GlobalKey key) {
    final context = key.currentContext;
    if (context != null) {
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
        alignment: 0.05,
      );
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
        title: const Text("Semua Kategori", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, letterSpacing: 0.3)),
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
              indicatorWeight: 3,
              labelColor: WarnaDesaPay.primary,
              unselectedLabelColor: WarnaDesaPay.textSub,
              labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              onTap: (index) {
                if (index == 0) _scrollToSection(_keyKategori1);
                if (index == 1) _scrollToSection(_keyKategori2);
                if (index == 2) _scrollToSection(_keyKategori3);
              },
              tabs: const [
                Tab(text: "Pulsa & Data"),
                Tab(text: "E-Wallet"),
                Tab(text: "Biller PPOB"),
              ],
            ),
          ),
        ),
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionKategori(
              key: _keyKategori1,
              icon: Icons.phone_iphone_rounded,
              judul: "Pulsa & Paket Data",
              items: [
                const DataLayanan(icon: Icons.phone_android_rounded, title: "Pulsa", color: Color(0xFFFF9F43), target: PulsaScreen()),
                const DataLayanan(icon: Icons.swap_horizontal_circle_rounded, title: "Transfer Pulsa", color: Color(0xFFFF6B6B), target: PpobGenericScreen(kategori: "Transfer Pulsa")),
                const DataLayanan(icon: Icons.flash_on_rounded, title: "Token PLN", color: Color(0xFFD97706), target: PpobGenericScreen(kategori: "PLN")),
                const DataLayanan(icon: Icons.star_rounded, title: "Tsel Spesial", color: Color(0xFFE52229), target: PpobGenericScreen(kategori: "Paket Data", brandFilter: "Telkomsel")),
                const DataLayanan(icon: Icons.bolt_rounded, title: "Aktivasi Tsel", color: Color(0xFFFA5252), target: PpobGenericScreen(kategori: "Paket Data", brandFilter: "Telkomsel")),
                const DataLayanan(icon: Icons.phone_in_talk_rounded, title: "Paket Nelpon", color: Color(0xFF0284C7), target: PpobGenericScreen(kategori: "Paket SMS Telepon")),
                const DataLayanan(icon: Icons.signal_cellular_alt_rounded, title: "Kuota Tri", color: Color(0xFF9333EA), target: PpobGenericScreen(kategori: "Paket Data", brandFilter: "Tri")),
                const DataLayanan(icon: Icons.signal_cellular_alt_rounded, title: "Kuota Indosat", color: Color(0xFFDB2777), target: PpobGenericScreen(kategori: "Paket Data", brandFilter: "Indosat")),
                const DataLayanan(icon: Icons.signal_cellular_alt_rounded, title: "Kuota Smart", color: Color(0xFFDB2777), target: PpobGenericScreen(kategori: "Paket Data", brandFilter: "Smartfren")),
                const DataLayanan(icon: Icons.signal_cellular_alt_rounded, title: "Kuota by.U", color: Color(0xFF0D9488), target: PpobGenericScreen(kategori: "Paket Data", brandFilter: "by.U")),
                const DataLayanan(icon: Icons.signal_cellular_alt_rounded, title: "Kuota XL", color: Color(0xFF0284C7), target: PpobGenericScreen(kategori: "Paket Data", brandFilter: "XL")),
                const DataLayanan(icon: Icons.signal_cellular_alt_rounded, title: "Kuota AXIS", color: Color(0xFF7E22CE), target: PpobGenericScreen(kategori: "Paket Data", brandFilter: "AXIS")),
              ],
            ),
            _buildSectionKategori(
              key: _keyKategori2,
              icon: Icons.account_balance_wallet_rounded,
              judul: "E-Wallet & E-Money",
              items: [
                const DataLayanan(icon: Icons.directions_car_filled_rounded, title: "MAXIM", color: Color(0xFFF59E0B), logoDomain: "taximaxim.com", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "MAXIM")),
                const DataLayanan(icon: Icons.electric_moped_rounded, title: "GRAB Driver", color: Color(0xFF16A34A), logoDomain: "grab.com", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "GRAB")),
                const DataLayanan(icon: Icons.two_wheeler_rounded, title: "inDrive", color: Color(0xFF22C55E), logoDomain: "indrive.com", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "INDRIVE")),
                const DataLayanan(icon: Icons.motorcycle_rounded, title: "Gojek Driver", color: Color(0xFF15803D), logoDomain: "gojek.com", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "Gojek Driver")),
                const DataLayanan(icon: Icons.shopping_bag_rounded, title: "ShopeePay", color: Color(0xFFF43F5E), logoDomain: "shopee.co.id", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "ShopeePay")),
                const DataLayanan(icon: Icons.account_balance_wallet_rounded, title: "DANA", color: Color(0xFF0284C7), logoDomain: "dana.id", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "DANA")),
                const DataLayanan(icon: Icons.payment_rounded, title: "LinkAja", color: Color(0xFFDC2626), logoDomain: "linkaja.id", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "LinkAja")),
                const DataLayanan(icon: Icons.credit_card_rounded, title: "OVO", color: Color(0xFF7C3AED), logoDomain: "ovo.id", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "OVO")),
                const DataLayanan(icon: Icons.wallet_rounded, title: "GOPAY", color: Color(0xFF0EA5E9), logoDomain: "gopay.co.id", target: PpobGenericScreen(kategori: "E-Money", brandFilter: "GoPay")),
              ],
            ),
            _buildSectionKategori(
              key: _keyKategori3,
              icon: Icons.receipt_long_rounded,
              judul: "Tagihan Bulanan & PPOB",
              items: [
                const DataLayanan(icon: Icons.receipt_long_rounded, title: "Pascabayar", color: Color(0xFF334155), target: PascabayarScreen(jenisLayanan: "PASCABAYAR")),
                const DataLayanan(icon: Icons.electric_meter_rounded, title: "Tagihan PLN", color: Color(0xFFD97706), target: PascabayarScreen(jenisLayanan: "LISTRIK")),
                const DataLayanan(icon: Icons.water_drop_rounded, title: "Air PDAM", color: Color(0xFF0284C7), target: PascabayarScreen(jenisLayanan: "PDAM")),
                const DataLayanan(icon: Icons.health_and_safety_rounded, title: "BPJS Kesh", color: Color(0xFF16A34A), target: PascabayarScreen(jenisLayanan: "BPJS")),
                const DataLayanan(icon: Icons.tv_rounded, title: "TV Kabel", color: Color(0xFFEA580C), target: PascabayarScreen(jenisLayanan: "TV KABEL")),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLayananTile(BuildContext context, DataLayanan data) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        if (data.target != null) {
          Navigator.push(context, MaterialPageRoute(builder: (_) => data.target!));
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text("Layanan ${data.pesan ?? data.title} segera hadir!"),
              behavior: SnackBarBehavior.floating,
              backgroundColor: WarnaDesaPay.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          );
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 54,
              height: 54,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: data.color.withOpacity(0.10),
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: data.color.withOpacity(0.10)),
              ),
              child: data.logoDomain != null
                  ? CachedNetworkImage(
                      imageUrl: 'https://www.google.com/s2/favicons?domain=${data.logoDomain}&sz=128',
                      fit: BoxFit.contain,
                      placeholder: (_, __) => Icon(data.icon, color: data.color, size: 27),
                      errorWidget: (_, __, ___) => Icon(data.icon, color: data.color, size: 27),
                    )
                  : Icon(data.icon, color: data.color, size: 27),
            ),
            const SizedBox(height: 8),
            Text(
              data.title,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: WarnaDesaPay.textMain),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionKategori({required GlobalKey key, required IconData icon, required String judul, required List<DataLayanan> items}) {
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: WarnaDesaPay.lightCard,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: WarnaDesaPay.shadow.withOpacity(0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 22, color: WarnaDesaPay.primary),
              const SizedBox(width: 10),
              Text(judul, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: WarnaDesaPay.textMain, letterSpacing: 0.2)),
            ],
          ),
          const SizedBox(height: 20),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              crossAxisSpacing: 12,
              mainAxisSpacing: 16,
              childAspectRatio: 0.75,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final data = items[index];
              return _buildLayananTile(context, data);
            },
          ),
        ],
      ),
    );
  }
}
