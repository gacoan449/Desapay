import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_tokens.dart';
import '../../config/support_contacts.dart';
import '../../services/saldo_service.dart';
import '../../features/home/repositories/home_menu_repository.dart';
import '../../features/home/widgets/home_menu_grid.dart';
import '../../features/home/repositories/home_banner_repository.dart';
import '../../features/home/models/home_menu.dart';
import '../../features/home/models/home_banner.dart';
import '../../features/home/widgets/home_banner_carousel.dart';
import '../../features/home/models/home_block.dart';
import '../../features/home/navigation/home_deep_link.dart';
import '../../features/home/repositories/home_layout_repository.dart';
import '../../features/home/rendering/home_block_registry.dart';
import '../../features/home/widgets/home_layout_view.dart';

// ============================================================
// SCREEN MODULER
// ============================================================
import '../saldo/topup_saldo_screen.dart';
import '../notifikasi/notifikasi_screen.dart' hide CustomBounce;
import '../ppob/semua_layanan_screen.dart';
import '../voucher/voucher_saya_screen.dart';
import '../../services/voucher_device_identity.dart';


class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.previewMode = false,
    this.previewLayout,
    this.previewIsNewUser = false,
    this.previewIsKycPending = false,
    this.previewMemberLevel = 'regular',
  });

  /// Preview memakai halaman dan renderer HomeScreen asli, tetapi seluruh
  /// interaksi diblokir oleh pembungkus dashboard admin.
  final bool previewMode;
  final HomeLayout? previewLayout;
  final bool previewIsNewUser;
  final bool previewIsKycPending;
  final String previewMemberLevel;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  AppTokens get _tokens =>
      Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  final ISaldoService _saldoService = SaldoService();
  final HomeMenuRepository _homeMenuRepository = HomeMenuRepository();
  final HomeBannerRepository _homeBannerRepository = HomeBannerRepository();
  late final Stream<List<HomeMenu>> _homeMenus;
  late final Stream<List<HomeBanner>> _homeBanners;
  final HomeLayoutRepository _homeLayoutRepository = HomeLayoutRepository();
  late Stream<HomeLayout> _homeLayout;

  final FirebaseFirestore _db =
      FirebaseFirestore.instance;

  bool _isSaldoHidden = false;

  // ============================================================
  // USER LOGIN TERKINI
  // ============================================================
  //
  // Tidak disimpan sebagai final agar selalu mengambil sesi
  // Firebase Authentication terbaru.
  //
  User? get _currentUser =>
      FirebaseAuth.instance.currentUser;

  // ============================================================
  // INIT
  // ============================================================
  @override
  void initState() {
    super.initState();
    _homeMenus = _homeMenuRepository.watchMenus();
    _homeBanners = _homeBannerRepository.watchBanners();
    _refreshHomeLayoutStream();
  }

  void _refreshHomeLayoutStream() {
    _homeLayout = widget.previewLayout != null
        ? Stream<HomeLayout>.value(widget.previewLayout!)
        : _homeLayoutRepository.watchLayout().asBroadcastStream();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.previewLayout, widget.previewLayout)) {
      _refreshHomeLayoutStream();
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  // ============================================================
  // FORMAT RUPIAH
  // ============================================================
  String _formatRupiah(int number) {
    final String value =
        number.abs().toString();

    final String formatted =
        value.replaceAllMapped(
      RegExp(
        r'(\d{1,3})(?=(\d{3})+(?!\d))',
      ),
      (Match m) => '${m[1]}.',
    );

    if (number < 0) {
      return '-$formatted';
    }

    return formatted;
  }

  // ============================================================
  // WHATSAPP CS
  // ============================================================
  Future<void> _launchWA() async {
    const String message =
        'Halo CS DesaPay, saya butuh bantuan terkait transaksi akun saya.';

    final Uri waUrl = Uri.parse(
      'https://wa.me/${SupportContacts.whatsappNumber}?text=${Uri.encodeComponent(message)}',
    );

    try {
      final bool canLaunch =
          await canLaunchUrl(waUrl);

      if (!canLaunch) {
        debugPrint(
          'WhatsApp URL tidak dapat dibuka.',
        );
        return;
      }

      await launchUrl(
        waUrl,
        mode:
            LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint(
        'Error membuka WhatsApp: $e',
      );
    }
  }

  // ============================================================
  // REFRESH
  // ============================================================
  Future<void> _onRefresh() async {
    HapticFeedback.mediumImpact();
    HomeMenuGrid.invalidateCatalogCache();

    try {
      await Future.wait([
        _homeMenuRepository.refresh(),
        _homeBannerRepository.refresh(),
        _homeLayoutRepository.refresh(),
      ]);
    } catch (error) {
      debugPrint('Refresh konfigurasi beranda gagal: $error');
    }

    if (mounted) {
      setState(() {
        if (!widget.previewMode) _refreshHomeLayoutStream();
      });
    }
  }

  // ============================================================
  // BUILD
  // ============================================================
  @override
  Widget build(
    BuildContext context,
  ) {
    final User? user =
        _currentUser;

    final String accountLabel =
        user?.phoneNumber ??
            user?.email ??
            'Akun DesaPay';

    return Scaffold(
      backgroundColor:
          _tokens.background,
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        color:
            _tokens.primary,
        backgroundColor:
            Colors.white,
        child:
            CustomScrollView(
          physics:
              const AlwaysScrollableScrollPhysics(
            parent:
                BouncingScrollPhysics(),
          ),
          slivers: [
            // ====================================================
            // HEADER
            // ====================================================
            SliverAppBar(
              expandedHeight: 300,
              pinned: true,
              elevation: 0,
              backgroundColor:
                  _tokens.primary,
              surfaceTintColor:
                  Colors.transparent,
              flexibleSpace:
                  FlexibleSpaceBar(
                background:
                    Container(
                  decoration:
                      BoxDecoration(
                    gradient:
                        LinearGradient(
                      colors: [
                        _tokens.primary,
                        const Color(
                          0xFF1D4ED8,
                        ),
                        _tokens.secondary,
                      ],
                      begin:
                          Alignment.topLeft,
                      end:
                          Alignment.bottomRight,
                    ),
                  ),
                  child:
                      SafeArea(
                    bottom: false,
                    child:
                        Padding(
                      padding:
                          const EdgeInsets.fromLTRB(
                        20,
                        12,
                        20,
                        0,
                      ),
                      child:
                          Column(
                        crossAxisAlignment:
                            CrossAxisAlignment
                                .start,
                        children: [
                          // ----------------------------------------
                          // TOP BAR
                          // ----------------------------------------
                          Row(
                            mainAxisAlignment:
                                MainAxisAlignment
                                    .spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding:
                                        const EdgeInsets
                                            .all(2),
                                    decoration:
                                        BoxDecoration(
                                      color: Colors
                                          .white
                                          .withOpacity(
                                        0.20,
                                      ),
                                      shape: BoxShape
                                          .circle,
                                    ),
                                    child:
                                        CircleAvatar(
                                      radius: 19,
                                      backgroundColor:
                                          _tokens.primary,
                                      child:
                                          Icon(
                                        Icons
                                            .person_rounded,
                                        size: 23,
                                        color: Colors
                                            .white,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(
                                    width: 11,
                                  ),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment
                                            .start,
                                    children: [
                                      Text(
                                        'DesaPay',
                                        style:
                                            TextStyle(
                                          color: Colors
                                              .white,
                                          fontSize:
                                              14,
                                          fontWeight:
                                              FontWeight
                                                  .w800,
                                        ),
                                      ),
                                      const SizedBox(
                                        height: 2,
                                      ),
                                      Text(
                                        accountLabel,
                                        style:
                                            TextStyle(
                                          color: Colors
                                              .white
                                              .withOpacity(
                                            0.78,
                                          ),
                                          fontSize:
                                              11,
                                          fontWeight:
                                              FontWeight
                                                  .w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  CustomBounce(
                                    onTap:
                                        _launchWA,
                                    child:
                                        _headerIconButton(
                                      Icons
                                          .headset_mic_rounded,
                                    ),
                                  ),
                                  const SizedBox(
                                    width: 9,
                                  ),
                                  CustomBounce(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder:
                                              (_) =>
                                                  const NotifikasiScreen(),
                                        ),
                                      );
                                    },
                                    child:
                                        Stack(
                                      clipBehavior:
                                          Clip.none,
                                      children: [
                                        _headerIconButton(
                                          Icons
                                              .notifications_active_rounded,
                                        ),
                                        Positioned(
                                          right:
                                              2,
                                          top: 1,
                                          child:
                                              Container(
                                            width:
                                                8,
                                            height:
                                                8,
                                            decoration:
                                                BoxDecoration(
                                              color:
                                                  Color(
                                                0xFFFF3B30,
                                              ),
                                              shape:
                                                  BoxShape
                                                      .circle,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),

                          const SizedBox(
                            height: 20,
                          ),

                          // ----------------------------------------
                          // SALDO
                          // ----------------------------------------
                          Text(
                            'Total Saldo',
                            style:
                                TextStyle(
                              color: Colors
                                  .white
                                  .withOpacity(
                                0.78,
                              ),
                              fontSize:
                                  12,
                              fontWeight:
                                  FontWeight
                                      .w600,
                            ),
                          ),

                          const SizedBox(
                            height: 3,
                          ),

                          StreamBuilder<int>(
                            stream:
                                user == null
                                    ? const Stream<
                                        int>.empty()
                                    : _saldoService
                                        .streamSaldo(
                                        user.uid,
                                      ),
                            builder:
                                (
                              context,
                              snapshot,
                            ) {
                              final int saldo = snapshot.data ?? 0;
                              final bool saldoError = snapshot.hasError;

                              return Row(
                                children: [
                                  Text(
                                    'Rp',
                                    style:
                                        TextStyle(
                                      color: Colors
                                          .white,
                                      fontSize:
                                          15,
                                      fontWeight:
                                          FontWeight
                                              .w800,
                                    ),
                                  ),
                                  const SizedBox(
                                    width: 5,
                                  ),
                                  Expanded(
                                    child:
                                        Text(
                                      _isSaldoHidden
                                          ? '••••••'
                                          : saldoError
                                              ? 'Tidak tersedia'
                                              : _formatRupiah(saldo),
                                      maxLines:
                                          1,
                                      overflow:
                                          TextOverflow
                                              .ellipsis,
                                      style:
                                          TextStyle(
                                        color:
                                            Colors.white,
                                        fontSize:
                                            30,
                                        fontWeight:
                                            FontWeight
                                                .w900,
                                        letterSpacing:
                                            0.2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(
                                    width: 8,
                                  ),
                                  if (saldoError)
                                    IconButton(
                                      tooltip: 'Coba muat saldo lagi',
                                      onPressed: () => setState(() {}),
                                      icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                                    ),
                                  CustomBounce(
                                    onTap:
                                        () {
                                      setState(
                                        () {
                                          _isSaldoHidden =
                                              !_isSaldoHidden;
                                        },
                                      );
                                    },
                                    child:
                                        Container(
                                      padding:
                                          const EdgeInsets
                                              .all(
                                        7,
                                      ),
                                      decoration:
                                          BoxDecoration(
                                        color: Colors
                                            .white
                                            .withOpacity(
                                          0.14,
                                        ),
                                        borderRadius:
                                            BorderRadius
                                                .circular(
                                          10,
                                        ),
                                      ),
                                      child:
                                          Icon(
                                        _isSaldoHidden
                                            ? Icons
                                                .visibility_off_rounded
                                            : Icons
                                                .visibility_rounded,
                                        color:
                                            Colors
                                                .white,
                                        size:
                                            19,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),

                          const SizedBox(
                            height: 17,
                          ),

                          // ----------------------------------------
                          // ISI SALDO FULL WIDTH
                          // ----------------------------------------
                          CustomBounce(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder:
                                      (_) =>
                                          const TopupSaldoScreen(),
                                ),
                              );
                            },
                            child:
                                Container(
                              height:
                                  52,
                              width:
                                  double.infinity,
                              padding:
                                  const EdgeInsets
                                      .symmetric(
                                horizontal:
                                    15,
                              ),
                              decoration:
                                  BoxDecoration(
                                color: Colors
                                    .white
                                    .withOpacity(
                                  0.14,
                                ),
                                borderRadius:
                                    BorderRadius
                                        .circular(
                                  16,
                                ),
                                border:
                                    Border.all(
                                  color: Colors
                                      .white
                                      .withOpacity(
                                    0.18,
                                  ),
                                ),
                              ),
                              child:
                                  Row(
                                children: [
                                  Container(
                                    width:
                                        35,
                                    height:
                                        35,
                                    decoration:
                                        BoxDecoration(
                                      color: Colors
                                          .white
                                          .withOpacity(
                                        0.18,
                                      ),
                                      shape:
                                          BoxShape
                                              .circle,
                                    ),
                                    child:
                                        Icon(
                                      Icons
                                          .add_rounded,
                                      color:
                                          Colors
                                              .white,
                                      size:
                                          23,
                                    ),
                                  ),
                                  const SizedBox(
                                    width: 11,
                                  ),
                                  Expanded(
                                    child:
                                        Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment
                                              .center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment
                                              .start,
                                      children: [
                                        Text(
                                          'Isi Saldo',
                                          style:
                                              TextStyle(
                                            color:
                                                Colors.white,
                                            fontSize:
                                                13,
                                            fontWeight:
                                                FontWeight
                                                    .w800,
                                          ),
                                        ),
                                        SizedBox(
                                          height:
                                              2,
                                        ),
                                        Text(
                                          'Tambah saldo dengan cepat',
                                          style:
                                              TextStyle(
                                            color:
                                                Colors.white70,
                                            fontSize:
                                                10,
                                            fontWeight:
                                                FontWeight
                                                    .w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons
                                        .arrow_forward_ios_rounded,
                                    color: Colors
                                        .white70,
                                    size:
                                        14,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // ====================================================
            // CONTENT
            // ====================================================
            SliverToBoxAdapter(
              child:
                  Container(
                decoration:
                    BoxDecoration(
                  color:
                      _tokens.background,
                  borderRadius:
                      BorderRadius.only(
                    topLeft:
                        Radius.circular(
                      24,
                    ),
                    topRight:
                        Radius.circular(
                      24,
                    ),
                  ),
                ),
                child:
                    Column(
                  crossAxisAlignment:
                      CrossAxisAlignment
                          .start,
                  children: [
                    const SizedBox(
                      height: 18,
                    ),

                    // ==================================================
                    // KONTEN BERANDA — DIATUR OLEH MESIN LEGO F2
                    // ==================================================
                    // Satu renderer agar urutan seluruh blok konten mengikuti konfigurasi Firestore.
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: widget.previewMode || _currentUser == null
                          ? const Stream<DocumentSnapshot<Map<String, dynamic>>>.empty()
                          : _db.collection('users').doc(_currentUser!.uid).snapshots(),
                      builder: (context, profileSnapshot) {
                        final profile = profileSnapshot.data?.data() ?? const <String, dynamic>{};
                        final rawCreatedAt = profile['createdAt'];
                        final createdAt = rawCreatedAt is Timestamp
                            ? rawCreatedAt.toDate()
                            : rawCreatedAt is DateTime
                                ? rawCreatedAt
                                : null;
                        final now = DateTime.now();
                        final isNewUser = widget.previewMode
                            ? widget.previewIsNewUser
                            : createdAt != null &&
                                !createdAt.isAfter(now) &&
                                now.difference(createdAt) < const Duration(days: 7);
                        final kycStatus =
                            (profile['kycStatus'] ?? '').toString().trim().toUpperCase();
                        final isKycPending = widget.previewMode
                            ? widget.previewIsKycPending
                            : kycStatus == 'PENDING' || kycStatus == 'MENUNGGU';
                        final memberLevel = widget.previewMode
                            ? widget.previewMemberLevel.trim().toLowerCase()
                            : (profile['member'] ?? 'regular').toString().trim().toLowerCase();

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (profileSnapshot.hasError)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                                child: Row(
                                  children: [
                                    const Expanded(child: Text('Info profil belum dapat dimuat. Bagian beranda lainnya tetap tersedia.', style: TextStyle(fontSize: 12))),
                                    TextButton(onPressed: () => setState(() {}), child: const Text('Coba lagi')),
                                  ],
                                ),
                              ),
                            HomeLayoutView(
                          layout: _homeLayout,
                          registry: HomeBlockRegistry.withDefaults(
                        builders: {
                          'banner_carousel': (_, __) => Column(
                                                          children: [
                                                            HomeBannerCarousel(banners: _homeBanners),
                                                            const SizedBox(height: 22),
                                                          ],
                                                        ),
                          'menu_grid': (context, block) => Column(
                                                          children: [
                                                            Padding(
                                                              padding: const EdgeInsets.symmetric(horizontal: 20),
                                                              child: Row(
                                                                children: [
                                                                  Expanded(
                                                                    child: Column(
                                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                                      children: [
                                                                        Text(
                                                                          'Layanan DesaPay',
                                                                          style: TextStyle(
                                                                            fontSize: 17,
                                                                            fontWeight: FontWeight.w900,
                                                                            color: _tokens.textMain,
                                                                          ),
                                                                        ),
                                                                        const SizedBox(height: 3),
                                                                        Text(
                                                                          'Semua kebutuhan dalam satu aplikasi',
                                                                          style: TextStyle(
                                                                            fontSize: 10,
                                                                            color: _tokens.textSub,
                                                                            fontWeight: FontWeight.w500,
                                                                          ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                  ),
                                                                  CustomBounce(
                                                                    onTap: () {
                                                                      Navigator.push(
                                                                        context,
                                                                        MaterialPageRoute(
                                                                          builder: (_) => const SemuaLayananScreen(),
                                                                        ),
                                                                      );
                                                                    },
                                                                    child: Container(
                                                                      padding: const EdgeInsets.symmetric(
                                                                        horizontal: 10,
                                                                        vertical: 7,
                                                                      ),
                                                                      decoration: BoxDecoration(
                                                                        color: _tokens.primary.withOpacity(0.08),
                                                                        borderRadius: BorderRadius.circular(10),
                                                                      ),
                                                                      child: Row(
                                                                        children: [
                                                                          Text(
                                                                            'Lihat semua',
                                                                            style: TextStyle(
                                                                              color: _tokens.primary,
                                                                              fontSize: 10,
                                                                              fontWeight: FontWeight.w800,
                                                                            ),
                                                                          ),
                                                                          const SizedBox(width: 4),
                                                                          Icon(
                                                                            Icons.arrow_forward_ios_rounded,
                                                                            size: 10,
                                                                            color: _tokens.primary,
                                                                          ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                            const SizedBox(height: 16),
                                                            Container(
                                                              margin: const EdgeInsets.symmetric(horizontal: 20),
                                                              padding: const EdgeInsets.all(14),
                                                              decoration: BoxDecoration(
                                                                color: Colors.white,
                                                                borderRadius: BorderRadius.circular(22),
                                                                boxShadow: [
                                                                  BoxShadow(
                                                                    color: Colors.black.withOpacity(0.035),
                                                                    blurRadius: 20,
                                                                    offset: const Offset(0, 8),
                                                                  ),
                                                                ],
                                                              ),
                                                              child: HomeMenuGrid(menus: _homeMenus),
                                                            ),
                                                            const SizedBox(height: 18),
                                                          ],
                                                        ),
                          'announcement': (_, __) => Container(
                                                          margin: const EdgeInsets.fromLTRB(20, 0, 20, 25),
                                                          padding: const EdgeInsets.symmetric(
                                                            horizontal: 13,
                                                            vertical: 11,
                                                          ),
                                                          decoration: BoxDecoration(
                                                            color: Colors.white,
                                                            borderRadius: BorderRadius.circular(15),
                                                            border: Border.all(color: _tokens.field),
                                                          ),
                                                          child: Row(
                                                            children: [
                                                              Container(
                                                                width: 34,
                                                                height: 34,
                                                                decoration: BoxDecoration(
                                                                  color: _tokens.primary.withOpacity(0.08),
                                                                  borderRadius: BorderRadius.circular(10),
                                                                ),
                                                                child: Icon(
                                                                  Icons.campaign_rounded,
                                                                  color: _tokens.primary,
                                                                  size: 19,
                                                                ),
                                                              ),
                                                              const SizedBox(width: 10),
                                                              Expanded(
                                                                child: StreamBuilder<QuerySnapshot>(
                                                                  stream: _db
                                                                      .collection('announcements')
                                                                      .orderBy('timestamp', descending: true)
                                                                      .limit(1)
                                                                      .snapshots(),
                                                                  builder: (context, snapshot) {
                                                                    var textBerjalan =
                                                                        'Selamat datang di DesaPay • Transaksi cepat dan aman.';
                                                                    if (snapshot.hasError) {
                                                                      textBerjalan = 'Pengumuman belum dapat dimuat.';
                                                                    }
                                                                    if (snapshot.hasData &&
                                                                        snapshot.data!.docs.isNotEmpty) {
                                                                      final raw = snapshot.data!.docs.first.data();
                                                                      if (raw is Map<String, dynamic>) {
                                                                        final pesan = raw['pesan'];
                                                                        if (pesan is String &&
                                                                            pesan.trim().isNotEmpty) {
                                                                          textBerjalan = pesan.trim();
                                                                        }
                                                                      }
                                                                    }
                                                                    if (snapshot.hasError) {
                                                                      return Row(children: [
                                                                        Expanded(child: Text(textBerjalan, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _tokens.textMain))),
                                                                        TextButton(onPressed: () => setState(() {}), child: const Text('Coba lagi')),
                                                                      ]);
                                                                    }
                                                                    return Text(
                                                                      textBerjalan,
                                                                      maxLines: 1,
                                                                      overflow: TextOverflow.ellipsis,
                                                                      style: TextStyle(
                                                                        fontSize: 11,
                                                                        fontWeight: FontWeight.w600,
                                                                        color: _tokens.textMain,
                                                                      ),
                                                                    );
                                                                  },
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                          'promo_cards': (_, __) => Column(
                                                          children: [
                                                            Padding(
                                                              padding: const EdgeInsets.symmetric(horizontal: 20),
                                                              child: Row(
                                                                children: [
                                                                  Expanded(
                                                                    child: Column(
                                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                                      children: [
                                                                        Text(
                                                                          'Promo & Keuntungan',
                                                                          style: TextStyle(
                                                                            fontSize: 16,
                                                                            fontWeight: FontWeight.w900,
                                                                            color: _tokens.textMain,
                                                                          ),
                                                                        ),
                                                                        const SizedBox(height: 3),
                                                                        Text(
                                                                          'Penawaran pilihan untuk transaksi harianmu',
                                                                          style: TextStyle(
                                                                            fontSize: 10,
                                                                            fontWeight: FontWeight.w500,
                                                                            color: _tokens.textSub,
                                                                          ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                            const SizedBox(height: 13),
                                                            SizedBox(
                                                              height: 142,
                                                              child: ListView(
                                                                scrollDirection: Axis.horizontal,
                                                                padding: const EdgeInsets.only(left: 20, right: 8),
                                                                physics: const BouncingScrollPhysics(),
                                                                children: [
                                                                  _modernPromoCard(
                                                                    width: 250,
                                                                    title: 'Pulsa & Data',
                                                                    target: 'screen:pulsa',
                                                                    subtitle: 'Transaksi kapan saja tanpa ribet',
                                                                    smallText: 'DESAPAY • CEPAT',
                                                                    icon: Icons.phone_android_rounded,
                                                                    startColor: const Color(0xFF2563EB),
                                                                    endColor: const Color(0xFF4F46E5),
                                                                  ),
                                                                  _modernPromoCard(
                                                                    width: 250,
                                                                    title: 'Layanan Tersedia',
                                                                    target: 'screen:semua_layanan',
                                                                    subtitle: 'Jelajahi produk digital yang tersedia',
                                                                    smallText: 'SEMUA DALAM SATU APP',
                                                                    icon: Icons.receipt_long_rounded,
                                                                    startColor: const Color(0xFF0F766E),
                                                                    endColor: const Color(0xFF0891B2),
                                                                  ),
                                                                  _modernPromoCard(
                                                                    width: 250,
                                                                    title: 'Top Up Digital',
                                                                    target: 'screen:semua_layanan',
                                                                    subtitle: 'Game, e-wallet dan voucher digital',
                                                                    smallText: 'PRAKTIS & AMAN',
                                                                    icon: Icons.account_balance_wallet_rounded,
                                                                    startColor: const Color(0xFF7C3AED),
                                                                    endColor: const Color(0xFFDB2777),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                            const SizedBox(height: 28),
                                                          ],
                                                        ),
                          'flash_promo': (_, __) => _buildVoucherPromo(flash: true),
                          'voucher_strip': (_, __) => _buildVoucherPromo(flash: false),
                          'service_highlights': (_, __) => Padding(
                                                          padding: const EdgeInsets.symmetric(horizontal: 20),
                                                          child: Row(
                                                            children: [
                                                              Expanded(
                                                                child: _miniInfoCard(
                                                                  icon: Icons.flash_on_rounded,
                                                                  title: 'Cepat',
                                                                  subtitle: 'Proses praktis',
                                                                ),
                                                              ),
                                                              const SizedBox(width: 9),
                                                              Expanded(
                                                                child: _miniInfoCard(
                                                                  icon: Icons.lock_rounded,
                                                                  title: 'Aman',
                                                                  subtitle: 'Data terlindungi',
                                                                ),
                                                              ),
                                                              const SizedBox(width: 9),
                                                              Expanded(
                                                                child: _miniInfoCard(
                                                                  icon: Icons.support_agent_rounded,
                                                                  title: 'CS',
                                                                  subtitle: 'Siap membantu',
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        )
                        },
                      ),
                          isNewUser: isNewUser,
                          isKycPending: isKycPending,
                          memberLevel: memberLevel.isEmpty ? 'regular' : memberLevel,
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 35),

                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoucherPromo({required bool flash}) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('vouchers')
          .where('isActive', isEqualTo: true).limit(20).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                const Expanded(child: Text('Promo belum dapat dimuat.', style: TextStyle(fontSize: 12))),
                TextButton(onPressed: () => setState(() {}), child: const Text('Coba lagi')),
              ],
            ),
          );
        }
        if (!snapshot.hasData) return const SizedBox.shrink();
        final now = DateTime.now().millisecondsSinceEpoch;
        final vouchers = snapshot.data!.docs.where((doc) {
          final data = doc.data();
          final start = data['startsAtMs'] is num ? (data['startsAtMs'] as num).toInt() : 0;
          final end = data['endsAtMs'] is num ? (data['endsAtMs'] as num).toInt() : 0;
          final used = data['usedCount'] is num ? (data['usedCount'] as num).toInt() : 0;
          final quota = data['totalQuota'] is num ? (data['totalQuota'] as num).toInt() : 0;
          return data['status'] == 'ACTIVE' && data['isActive'] == true &&
              (start == 0 || now >= start) && (end == 0 || now < end) &&
              (quota == 0 || used < quota);
        }).toList();
        if (vouchers.isEmpty) return const SizedBox.shrink();
        final children = vouchers.map((doc) {
          final data = doc.data();
          final type = (data['discountType'] ?? '').toString();
          final value = data['value'] ?? 0;
          final benefit = type == 'PERCENT' ? '$value% OFF'
              : type == 'CASHBACK' ? 'Cashback Rp $value'
              : type == 'FREE_ADMIN_FEE' ? 'Gratis biaya admin'
              : 'Potongan Rp $value';
          return Container(
            width: flash ? 245 : 205,
            margin: const EdgeInsets.only(right: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: flash
                    ? const [Color(0xFF1D4ED8), Color(0xFF7C3AED)]
                    : const [Color(0xFFEFF6FF), Color(0xFFE0E7FF)],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text((data['title'] ?? doc.id).toString(),
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w900,
                        color: flash ? Colors.white : _tokens.textMain)),
                const SizedBox(height: 5),
                Text(benefit, style: TextStyle(fontWeight: FontWeight.w800,
                    color: flash ? Colors.white : _tokens.primary)),
                if (flash && data['endsAtMs'] is num && (data['endsAtMs'] as num) > now)
                  StreamBuilder<int>(
                    stream: Stream<int>.periodic(const Duration(seconds: 1),
                        (_) => DateTime.now().millisecondsSinceEpoch),
                    initialData: now,
                    builder: (context, tick) {
                      final remaining = Duration(milliseconds:
                          (((data['endsAtMs'] as num).toInt()) - (tick.data ?? now)).clamp(0, 864000000).toInt());
                      final countdown = '${remaining.inDays}d ${remaining.inHours.remainder(24).toString().padLeft(2, '0')}:${remaining.inMinutes.remainder(60).toString().padLeft(2, '0')}:${remaining.inSeconds.remainder(60).toString().padLeft(2, '0')}';
                      return Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text('Berakhir dalam $countdown',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700,
                                color: flash ? Colors.white70 : _tokens.textSub)),
                      );
                    },
                  ),
                const Spacer(),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () async {
                      try {
                        final deviceKey = await VoucherDeviceIdentity.getKey();
                        await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
                            .httpsCallable('claimVoucher').call({'code': doc.id, 'deviceKey': deviceKey});
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Voucher berhasil diklaim. Cek Voucher Saya saat transaksi.')),
                        );
                      } on FirebaseFunctionsException catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(e.message ?? 'Voucher belum dapat diklaim.')),
                        );
                      }
                    },
                    child: Text('Klaim', style: TextStyle(
                        color: flash ? Colors.white : _tokens.primary,
                        fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          );
        }).toList();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(children: [
                  Expanded(child: Text(flash ? 'Promo Kilat' : 'Voucher Pilihan',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900,
                          color: _tokens.textMain))),
                  TextButton(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(
                      builder: (_) => const VoucherSayaScreen(),
                    )),
                    child: const Text('Voucher Saya'),
                  ),
                ]),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: flash ? 142 : 126,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(left: 20, right: 8),
                  children: children,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ============================================================
  // HEADER ICON
  // ============================================================
  Widget _headerIconButton(
    IconData icon,
  ) {
    return Container(
      width: 37,
      height: 37,
      decoration:
          BoxDecoration(
        color: Colors.white
            .withOpacity(
          0.12,
        ),
        borderRadius:
            BorderRadius
                .circular(
          12,
        ),
      ),
      child:
          Icon(
        icon,
        color: Colors
            .white,
        size: 19,
      ),
    );
  }

  // ============================================================
  // MODERN PROMO
  // ============================================================
  Widget _modernPromoCard({
    required double width,
    required String title,
    required String subtitle,
    required String smallText,
    String? target,
    required IconData icon,
    required Color startColor,
    required Color endColor,
  }) {
    final card = Container(
        width: width,
        margin:
            const EdgeInsets
                .only(
          right: 10,
        ),
        padding:
            const EdgeInsets
                .all(
          17,
        ),
        decoration:
            BoxDecoration(
          gradient:
              LinearGradient(
            colors: [
              startColor,
              endColor,
            ],
            begin:
                Alignment.topLeft,
            end:
                Alignment.bottomRight,
          ),
          borderRadius:
              BorderRadius
                  .circular(
            21,
          ),
          boxShadow: [
            BoxShadow(
              color: startColor
                  .withOpacity(
                0.20,
              ),
              blurRadius:
                  15,
              offset:
                  const Offset(
                0,
                8,
              ),
            ),
          ],
        ),
        child:
            Stack(
          children: [
            Positioned(
              right: -8,
              bottom: -12,
              child:
                  Container(
                width: 105,
                height: 105,
                decoration:
                    BoxDecoration(
                  shape:
                      BoxShape.circle,
                  color: Colors.white
                      .withOpacity(
                    0.08,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 15,
              top: 15,
              child:
                  Container(
                width: 43,
                height: 43,
                decoration:
                    BoxDecoration(
                  color: Colors
                      .white
                      .withOpacity(
                    0.13,
                  ),
                  shape:
                      BoxShape.circle,
                ),
                child:
                    Icon(
                  icon,
                  color:
                      Colors.white,
                  size:
                      23,
                ),
              ),
            ),
            Column(
              crossAxisAlignment:
                  CrossAxisAlignment
                      .start,
              children: [
                Text(
                  smallText,
                  style:
                      TextStyle(
                    color: Colors
                        .white70,
                    fontSize: 8,
                    fontWeight:
                        FontWeight
                            .w900,
                    letterSpacing:
                        0.8,
                  ),
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 1,
                  overflow:
                      TextOverflow
                          .ellipsis,
                  style:
                      TextStyle(
                    color: Colors
                        .white,
                    fontSize: 17,
                    fontWeight:
                        FontWeight
                            .w900,
                  ),
                ),
                const SizedBox(
                  height: 4,
                ),
                SizedBox(
                  width: 175,
                  child:
                      Text(
                    subtitle,
                    maxLines: 2,
                    overflow:
                        TextOverflow
                            .ellipsis,
                    style:
                        TextStyle(
                      color:
                          Colors.white70,
                      fontSize:
                          10,
                      height:
                          1.3,
                      fontWeight:
                          FontWeight
                              .w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
    );
    if (target == null) return card;
    return CustomBounce(
      onTap: () => HomeDeepLink.open(context, target),
      child: card,
    );
  }

  // ============================================================
  // MINI INFO
  // ============================================================
  Widget _miniInfoCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding:
          const EdgeInsets
              .symmetric(
        horizontal: 10,
        vertical: 12,
      ),
      decoration:
          BoxDecoration(
        color:
            Colors.white,
        borderRadius:
            BorderRadius
                .circular(
          15,
        ),
        border:
            Border.all(
          color:
              _tokens.field,
        ),
      ),
      child:
          Column(
        children: [
          Icon(
            icon,
            size: 20,
            color:
                _tokens.primary,
          ),
          const SizedBox(
            height: 6,
          ),
          Text(
            title,
            style:
                TextStyle(
              fontSize: 10,
              fontWeight:
                  FontWeight
                      .w800,
              color:
                  _tokens.textMain,
            ),
          ),
          const SizedBox(
            height: 2,
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow:
                TextOverflow
                    .ellipsis,
            style:
                TextStyle(
              fontSize: 8,
              fontWeight:
                  FontWeight
                      .w500,
              color:
                  _tokens.textSub,
            ),
          ),
        ],
      ),
    );
  }
}

// ================================================================
// CUSTOM BOUNCE
// ================================================================
class CustomBounce
    extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const CustomBounce({
    super.key,
    required this.child,
    required this.onTap,
  });

  @override
  State<CustomBounce>
      createState() =>
          _CustomBounceState();
}

class _CustomBounceState
    extends State<CustomBounce>
    with SingleTickerProviderStateMixin {
  late AnimationController
      _controller;

  late Animation<double>
      _scaleAnimation;

  @override
  void initState() {
    super.initState();

    _controller =
        AnimationController(
      vsync: this,
      duration:
          const Duration(
        milliseconds: 130,
      ),
    );

    _scaleAnimation =
        Tween<double>(
      begin: 1.0,
      end: 0.94,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve:
            Curves.easeOut,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) {
    return GestureDetector(
      onTapDown: (_) {
        _controller
            .forward();
      },
      onTapUp: (_) {
        _controller
            .reverse();

        widget.onTap();
      },
      onTapCancel: () {
        _controller
            .reverse();
      },
      child:
          ScaleTransition(
        scale:
            _scaleAnimation,
        child:
            widget.child,
      ),
    );
  }
}
