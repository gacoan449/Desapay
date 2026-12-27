import 'package:flutter/material.dart';

import '../../config/app_tokens.dart';
import '../../services/voucher_backend_service.dart';
import '../../services/voucher_device_identity.dart';
import '../../widgets/corporate/coupon_ticket_card.dart';

/// Halaman korporat "Voucher Saya" dengan katalog tiket kupon real-time,
/// filter kategori dengan indikator dot baru, klaim atomik, dan Riwayat.
class MyVouchersScreen extends StatefulWidget {
  const MyVouchersScreen({
    super.key,
    this.selectionMode = false,
    this.initialCategory = 'ALL',
    this.highlightCode,
    this.appliedUserVoucherId,
    this.subtotalForCheck,
  });

  final bool selectionMode;
  final String initialCategory;
  final String? highlightCode;
  final String? appliedUserVoucherId;
  final int? subtotalForCheck;

  @override
  State<MyVouchersScreen> createState() => _MyVouchersScreenState();
}

class _MyVouchersScreenState extends State<MyVouchersScreen>
    with SingleTickerProviderStateMixin {
  final _codeController = TextEditingController();
  late final TabController _tabController;

  bool _loading = true;
  bool _claimingCode = false;
  final Set<String> _claimingIds = {};
  String? _error;

  List<Map<String, dynamic>> _catalog = [];
  List<Map<String, dynamic>> _userVouchers = [];

  static const _tabs = ['ALL', 'BELANJAKU', 'PPOB', 'AI'];

  @override
  void initState() {
    super.initState();
    final initialIdx = _tabs.indexOf(widget.initialCategory.toUpperCase());
    _tabController = TabController(
      length: _tabs.length,
      vsync: this,
      initialIndex: initialIdx >= 0 ? initialIdx : 0,
    );
    _load();
  }

  @override
  void dispose() {
    _codeController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await VoucherBackendService.listCatalog();
      final rawCatalog = data['catalog'];
      final rawMine = data['userVouchers'];
      _catalog = rawCatalog is List
          ? rawCatalog.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : [];
      _userVouchers = rawMine is List
          ? rawMine.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : [];
    } on VoucherBackendException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Voucher Saya belum dapat dimuat. Periksa koneksi lalu coba lagi.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic>? _activeUserVoucherFor(String voucherId) {
    for (final uv in _userVouchers) {
      if (uv['voucher_id']?.toString() == voucherId &&
          uv['status']?.toString().toUpperCase() == 'AVAILABLE') {
        return uv;
      }
    }
    return null;
  }

  bool _isNew(Map<String, dynamic> v) {
    final raw = v['created_at']?.toString();
    if (raw == null) return false;
    final dt = DateTime.tryParse(raw);
    if (dt == null) return false;
    return DateTime.now().difference(dt).inHours <= 72;
  }

  int _countForCategory(String cat) {
    return _catalog.where((v) {
      final vCat = (v['category'] ?? 'ALL').toString().toUpperCase();
      return cat == 'ALL' || vCat == cat || vCat == 'ALL';
    }).length;
  }

  bool _hasNewInCategory(String cat) {
    return _catalog.any((v) {
      final vCat = (v['category'] ?? 'ALL').toString().toUpperCase();
      return (cat == 'ALL' || vCat == cat) && _isNew(v);
    });
  }

  Future<void> _claimByCode() async {
    final code = _codeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan kode voucher terlebih dahulu.')),
      );
      return;
    }
    setState(() => _claimingCode = true);
    try {
      final deviceKey = await VoucherDeviceIdentity.getKey();
      await VoucherBackendService.atomicClaim(code: code, deviceKey: deviceKey);
      _codeController.clear();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Voucher $code berhasil diklaim!')),
        );
      }
    } on VoucherBackendException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal mengklaim voucher. Coba lagi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _claimingCode = false);
    }
  }

  Future<void> _claimCatalogVoucher(Map<String, dynamic> voucher) async {
    final id = voucher['id']?.toString() ?? '';
    final code = voucher['code']?.toString() ?? '';
    if (id.isEmpty || _claimingIds.contains(id)) return;
    setState(() => _claimingIds.add(id));
    try {
      final deviceKey = await VoucherDeviceIdentity.getKey();
      await VoucherBackendService.atomicClaim(
        voucherId: id,
        code: code,
        deviceKey: deviceKey,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Voucher $code berhasil diklaim!')),
        );
      }
    } on VoucherBackendException catch (e) {
      // Kalah cepat: langsung ubah kartu menjadi Kuota Habis.
      if (e.errorCode == 'VOUCHER_QUOTA_EXHAUSTED') {
        setState(() {
          for (final item in _catalog) {
            if (item['id']?.toString() == id) {
              item['status'] = 'EXHAUSTED';
              item['quota_claimed'] = item['quota_total'];
            }
          }
        });
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal mengklaim voucher. Coba lagi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _claimingIds.remove(id));
    }
  }

  void _useVoucher(Map<String, dynamic> voucher, Map<String, dynamic> userVoucher) {
    final payload = <String, dynamic>{
      'userVoucherId': userVoucher['id']?.toString() ?? '',
      'voucherCode': voucher['code']?.toString() ?? '',
      'title': voucher['title']?.toString() ?? '',
      'category': voucher['category']?.toString() ?? 'ALL',
      'discountType': voucher['discount_type']?.toString() ?? 'FIXED',
      'discountValue': (voucher['discount_value'] as num?)?.toInt() ?? 0,
      'maxDiscount': (voucher['max_discount'] as num?)?.toInt(),
      'minSpend': (voucher['min_spend'] as num?)?.toInt() ?? 0,
    };
    Navigator.pop(context, payload);
  }

  void _openHistorySheet() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = theme.extension<AppTokens>() ??
        (isDark ? AppTokens.dark : AppTokens.light);

    final used = _userVouchers
        .where((e) => e['status']?.toString().toUpperCase() == 'REDEEMED')
        .toList();
    final expired = _userVouchers
        .where((e) => e['status']?.toString().toUpperCase() == 'EXPIRED')
        .toList();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DefaultTabController(
        length: 2,
        child: Container(
          height: MediaQuery.of(context).size.height * 0.65,
          decoration: BoxDecoration(
            color: tokens.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Riwayat Voucher',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: tokens.textMain,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(Icons.close_rounded, color: tokens.textSub),
                    ),
                  ],
                ),
              ),
              TabBar(
                labelColor: const Color(0xFF1565C0),
                unselectedLabelColor: tokens.textSub,
                indicatorColor: const Color(0xFF1565C0),
                tabs: [
                  Tab(text: 'Terpakai (${used.length})'),
                  Tab(text: 'Kedaluwarsa (${expired.length})'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildHistoryList(used, tokens, CouponCardActionState.applied),
                    _buildHistoryList(expired, tokens, CouponCardActionState.expired),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryList(
    List<Map<String, dynamic>> items,
    AppTokens tokens,
    CouponCardActionState state,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          state == CouponCardActionState.applied
              ? 'Belum ada voucher yang terpakai.'
              : 'Belum ada voucher yang kedaluwarsa.',
          style: TextStyle(color: tokens.textSub, fontSize: 13),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final uv = items[i];
        final v = uv['voucher'] is Map
            ? Map<String, dynamic>.from(uv['voucher'] as Map)
            : <String, dynamic>{};
        return CouponTicketCard(
          code: (v['code'] ?? '-').toString(),
          title: (v['title'] ?? 'Voucher').toString(),
          category: (v['category'] ?? 'ALL').toString(),
          discountType: (v['discount_type'] ?? 'FIXED').toString(),
          discountValue: (v['discount_value'] as num?)?.toInt() ?? 0,
          maxDiscount: (v['max_discount'] as num?)?.toInt(),
          minSpend: (v['min_spend'] as num?)?.toInt() ?? 0,
          expiresAt: DateTime.tryParse((v['expires_at'] ?? '').toString()),
          terms: (v['terms'] ?? '').toString(),
          actionState: state,
        );
      },
    );
  }

  Widget _buildCategoryTab(String category, String label) {
    final count = _countForCategory(category);
    final hasNew = _hasNewInCategory(category) && category != 'ALL' && category != 'AI';
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label ($count)'),
          if (hasNew) ...[
            const SizedBox(width: 4),
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: Color(0xFF00897B),
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildListForCategory(String cat, AppTokens tokens) {
    final filtered = _catalog.where((v) {
      final vCat = (v['category'] ?? 'ALL').toString().toUpperCase();
      return cat == 'ALL' || vCat == cat || vCat == 'ALL';
    }).toList();

    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF1565C0)),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: tokens.textSub)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }
    if (filtered.isEmpty) {
      return Center(
        child: Text(
          'Belum ada voucher tersedia pada kategori ini.',
          style: TextStyle(color: tokens.textSub, fontSize: 13),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      color: const Color(0xFF1565C0),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        itemCount: filtered.length,
        itemBuilder: (_, idx) {
          final v = filtered[idx];
          final vid = v['id']?.toString() ?? '';
          final code = (v['code'] ?? '').toString();
          final status = (v['status'] ?? 'ACTIVE').toString().toUpperCase();
          final expiresAt = DateTime.tryParse((v['expires_at'] ?? '').toString());
          final isExpired = status == 'EXPIRED' ||
              (expiresAt != null && expiresAt.isBefore(DateTime.now()));
          final isExhausted = status == 'EXHAUSTED' ||
              (((v['quota_total'] as num?)?.toInt() ?? 0) > 0 &&
                  ((v['quota_claimed'] as num?)?.toInt() ?? 0) >=
                      ((v['quota_total'] as num?)?.toInt() ?? 0));
          final uv = _activeUserVoucherFor(vid);
          final isApplied = uv != null &&
              widget.appliedUserVoucherId != null &&
              uv['id']?.toString() == widget.appliedUserVoucherId;

          final CouponCardActionState actionState;
          if (isApplied) {
            actionState = CouponCardActionState.applied;
          } else if (uv != null && !isExpired) {
            actionState = CouponCardActionState.use;
          } else if (isExpired) {
            actionState = CouponCardActionState.expired;
          } else if (isExhausted) {
            actionState = CouponCardActionState.exhausted;
          } else {
            actionState = CouponCardActionState.claim;
          }

          return CouponTicketCard(
            code: code,
            title: (v['title'] ?? code).toString(),
            category: (v['category'] ?? 'ALL').toString(),
            discountType: (v['discount_type'] ?? 'FIXED').toString(),
            discountValue: (v['discount_value'] as num?)?.toInt() ?? 0,
            maxDiscount: (v['max_discount'] as num?)?.toInt(),
            minSpend: (v['min_spend'] as num?)?.toInt() ?? 0,
            quotaTotal: (v['quota_total'] as num?)?.toInt() ?? 0,
            quotaClaimed: (v['quota_claimed'] as num?)?.toInt() ?? 0,
            expiresAt: expiresAt,
            isNew: _isNew(v),
            isLimitedBadge: v['is_limited_badge'] == true,
            terms: (v['terms'] ?? '').toString(),
            actionState: actionState,
            loading: _claimingIds.contains(vid),
            highlighted: widget.highlightCode != null &&
                widget.highlightCode!.toUpperCase() == code.toUpperCase(),
            onAction: actionState == CouponCardActionState.claim
                ? () => _claimCatalogVoucher(v)
                : actionState == CouponCardActionState.use && uv != null
                    ? () => _useVoucher(v, uv)
                    : null,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = theme.extension<AppTokens>() ??
        (isDark ? AppTokens.dark : AppTokens.light);
    final pageBg = isDark ? tokens.background : const Color(0xFFF4F6F9);

    return Scaffold(
      backgroundColor: pageBg,
      appBar: AppBar(
        backgroundColor: isDark ? tokens.surface : const Color(0xFF1565C0),
        foregroundColor: isDark ? tokens.textMain : Colors.white,
        elevation: 0,
        title: const Text(
          'Voucher Saya',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        actions: [
          TextButton.icon(
            onPressed: _openHistorySheet,
            icon: Icon(
              Icons.history_rounded,
              size: 18,
              color: isDark ? tokens.textMain : Colors.white,
            ),
            label: Text(
              'Riwayat',
              style: TextStyle(
                color: isDark ? tokens.textMain : Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: Container(
            color: tokens.surface,
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: const Color(0xFF1565C0),
              indicatorWeight: 2.5,
              labelColor: const Color(0xFF1565C0),
              unselectedLabelColor: tokens.textSub,
              labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              tabs: [
                _buildCategoryTab('ALL', 'Semua'),
                _buildCategoryTab('BELANJAKU', 'Belanjaku'),
                _buildCategoryTab('PPOB', 'PPOB'),
                _buildCategoryTab('AI', 'AI'),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Top manual voucher code claim bar
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: tokens.surface,
              border: Border(bottom: BorderSide(color: tokens.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _codeController,
                    textCapitalization: TextCapitalization.characters,
                    style: TextStyle(
                      color: tokens.textMain,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: pageBg,
                      hintText: 'Masukkan Kode Voucher (cth. 20PROMO)',
                      hintStyle: TextStyle(
                        color: tokens.textSub,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0,
                      ),
                      prefixIcon: Icon(Icons.confirmation_num_outlined, size: 18, color: tokens.textSub),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: tokens.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: tokens.border),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 42,
                  child: FilledButton(
                    onPressed: _claimingCode ? null : _claimByCode,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1565C0),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: _claimingCode
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Klaim', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: _tabs.map((cat) => _buildListForCategory(cat, tokens)).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
