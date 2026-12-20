import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../config/app_tokens.dart';
import 'ppob_generic_screen.dart'; 

class SemuaLayananScreen extends StatelessWidget {
  const SemuaLayananScreen({super.key});

  void _bukaLayanan(BuildContext context, _ItemData item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PpobGenericScreen(
          kategori: item.category ?? item.title,
          brandFilter: item.brandFilter,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: tokens.surface,
        foregroundColor: tokens.textMain,
        title: const Text(
          "Semua Produk & Layanan",
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        children: [
          _buildKategoriSection(
            context,
            tokens: tokens,
            judul: "Telekomunikasi",
            layanan: [
              _ItemData("Pulsa Murah", Icons.phone_android_rounded, const Color(0xFFEFF6FF), tokens.primary),
              _ItemData("Paket Data", Icons.wifi_tethering_rounded, const Color(0xFFF0F9FF), const Color(0xFF0284C7)),
              _ItemData("Telkom", Icons.phone_in_talk_rounded, const Color(0xFFFEE2E2), const Color(0xFFDC2626)),
            ],
          ),
          Container(height: 8, color: tokens.background), 
          _buildKategoriSection(
            context,
            tokens: tokens,
            judul: "Tagihan & Gaya Hidup",
            // Inquiry/pembayaran pascabayar belum tersedia; jangan arahkan pengguna
            // ke form yang pasti berakhir ditolak.
            layanan: [],
          ),
          Container(height: 8, color: tokens.background),
          _buildKategoriSection(
            context,
            tokens: tokens,
            judul: "Hiburan & Top Up",
            layanan: [
              _ItemData("Top Up Games", Icons.sports_esports_rounded, const Color(0xFFFFF1F2), const Color(0xFFE11D48)),
              _ItemData("DANA", Icons.account_balance_wallet_rounded, const Color(0xFFEAF2FF), const Color(0xFF1476E8), category: "E-Money", brandFilter: "DANA", logoDomain: "dana.id"),
              _ItemData("GoPay", Icons.wallet_rounded, const Color(0xFFEAF8F0), const Color(0xFF00A86B), category: "E-Money", brandFilter: "GoPay", logoDomain: "gopay.co.id"),
              _ItemData("ShopeePay", Icons.shopping_bag_rounded, const Color(0xFFFFF0E8), const Color(0xFFEE4D2D), category: "E-Money", brandFilter: "ShopeePay", logoDomain: "shopee.co.id"),
              _ItemData("OVO", Icons.account_balance_wallet_rounded, const Color(0xFFF2ECFF), const Color(0xFF5B2DAA), category: "E-Money", brandFilter: "OVO", logoDomain: "ovo.id"),
              _ItemData("LinkAja", Icons.wallet_rounded, const Color(0xFFFFEEEE), const Color(0xFFE32636), category: "E-Money", brandFilter: "LinkAja", logoDomain: "linkaja.id"),
              _ItemData("Streaming", Icons.play_circle_filled_rounded, const Color(0xFFFFF7ED), const Color(0xFFEA580C)),
            ],
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  double _serviceTileAspectRatio(BuildContext context) {
    final reportedWidth = MediaQuery.sizeOf(context).width;
    final width = reportedWidth > 0 ? reportedWidth : 360.0;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final tileWidth = (width - 40 - (12 * 3)) / 4;
    final tileHeight = 54 + 8 + (30 * textScale) + 16;
    return tileWidth / tileHeight;
  }

  Widget _buildKategoriSection(
    BuildContext context, {
    required AppTokens tokens,
    required String judul,
    required List<_ItemData> layanan,
  }) {
    if (layanan.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            judul,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: tokens.textMain,
            ),
          ),
          const SizedBox(height: 20),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              crossAxisSpacing: 12,
              mainAxisSpacing: 20,
              childAspectRatio: _serviceTileAspectRatio(context),
            ),
            itemCount: layanan.length,
            itemBuilder: (context, index) {
              final item = layanan[index];
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _bukaLayanan(context, item),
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
                          color: item.bgColor,
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: item.logoDomain != null
                            ? CachedNetworkImage(
                                imageUrl: 'https://www.google.com/s2/favicons?domain=${item.logoDomain}&sz=128',
                                fit: BoxFit.contain,
                                placeholder: (_, __) => Icon(item.icon, color: item.iconColor, size: 27),
                                errorWidget: (_, __, ___) => Icon(item.icon, color: item.iconColor, size: 27),
                              )
                            : Icon(item.icon, color: item.iconColor, size: 27),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: tokens.textMain),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ItemData {
  final String title;
  final IconData icon;
  final Color bgColor;
  final Color iconColor;
  final String? category;
  final String? brandFilter;
  final String? logoDomain;

  _ItemData(
    this.title,
    this.icon,
    this.bgColor,
    this.iconColor, {
    this.category,
    this.brandFilter,
    this.logoDomain,
  });
}
