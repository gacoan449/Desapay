import 'package:flutter/material.dart';

import '../../config/app_tokens.dart';
import '../../screens/voucher/my_vouchers_screen.dart';
import '../../services/voucher_backend_service.dart';

/// Format angka Rupiah dengan pemisah titik sederhana (mis. 50000 -> Rp50.000).
String formatRupiahCorporate(int amount) {
  final neg = amount < 0;
  final str = amount.abs().toString();
  final buf = StringBuffer();
  for (int i = 0; i < str.length; i++) {
    if (i > 0 && (str.length - i) % 3 == 0) buf.write('.');
    buf.write(str[i]);
  }
  return '${neg ? '-' : ''}Rp$buf';
}

/// Modal Bottom Sheet Checkout sekelas corporate:
/// - Rincian harga jujur & rapi dengan `tabularFigures()`.
/// - Biaya admin dicoret jika gratis (`Rp2.500` -> `Gratis`).
/// - Toggle tukar Koin langsung (`1 Koin = Rp1`) dengan animasi angka berjalan.
/// - Tombol CTA spesifik & anti-double click: `Bayar RpXX.XXX`.
class CorporateCheckoutSheet extends StatefulWidget {
  const CorporateCheckoutSheet({
    super.key,
    required this.title,
    required this.subtotal,
    required this.onPay,
    this.subtitle,
    this.adminFee = 0,
    this.normalAdminFee = 0,
    this.discount = 0,
    this.availableCoins = 0,
    this.paymentMethodLabel = 'Saldo DesaPay',
    this.paymentMethodBalance,
    this.onChangePaymentMethod,
    this.voucherCategory = 'ALL',
    this.onTapVoucher,
    this.appliedVoucherCode,
    this.appliedUserVoucherId,
  });

  final String title;
  final String? subtitle;
  final int subtotal;
  final int adminFee;
  final int normalAdminFee;
  final int discount;
  final int availableCoins;
  final String paymentMethodLabel;
  final int? paymentMethodBalance;
  final VoidCallback? onChangePaymentMethod;
  final String voucherCategory;
  final VoidCallback? onTapVoucher;
  final String? appliedVoucherCode;
  final String? appliedUserVoucherId;
  final Future<void> Function({
    required int totalPay,
    required int coinsUsed,
  }) onPay;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required int subtotal,
    required Future<void> Function({
      required int totalPay,
      required int coinsUsed,
    }) onPay,
    String? subtitle,
    int adminFee = 0,
    int normalAdminFee = 0,
    int discount = 0,
    int availableCoins = 0,
    String paymentMethodLabel = 'Saldo DesaPay',
    int? paymentMethodBalance,
    VoidCallback? onChangePaymentMethod,
    String voucherCategory = 'ALL',
    VoidCallback? onTapVoucher,
    String? appliedVoucherCode,
    String? appliedUserVoucherId,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CorporateCheckoutSheet(
        title: title,
        subtitle: subtitle,
        subtotal: subtotal,
        adminFee: adminFee,
        normalAdminFee: normalAdminFee,
        discount: discount,
        availableCoins: availableCoins,
        paymentMethodLabel: paymentMethodLabel,
        paymentMethodBalance: paymentMethodBalance,
        onChangePaymentMethod: onChangePaymentMethod,
        voucherCategory: voucherCategory,
        onTapVoucher: onTapVoucher,
        appliedVoucherCode: appliedVoucherCode,
        appliedUserVoucherId: appliedUserVoucherId,
        onPay: onPay,
      ),
    );
  }

  @override
  State<CorporateCheckoutSheet> createState() => _CorporateCheckoutSheetState();
}

class _CorporateCheckoutSheetState extends State<CorporateCheckoutSheet> {
  bool _useCoins = false;
  bool _loading = false;
  String? _selectedVoucherCode;
  int _selectedVoucherDiscount = 0;

  @override
  void initState() {
    super.initState();
    _selectedVoucherCode = widget.appliedVoucherCode;
  }

  int get _effectiveDiscount =>
      _selectedVoucherDiscount > 0 ? _selectedVoucherDiscount : widget.discount;

  int get _beforeCoins =>
      (widget.subtotal + widget.adminFee - _effectiveDiscount).clamp(0, 1 << 30);

  int get _coinsUsed => _useCoins
      ? widget.availableCoins.clamp(0, _beforeCoins)
      : 0;

  int get _totalPay => (_beforeCoins - _coinsUsed).clamp(0, 1 << 30);

  Future<void> _submit() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await widget.onPay(totalPay: _totalPay, coinsUsed: _coinsUsed);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = theme.extension<AppTokens>() ??
        (isDark ? AppTokens.dark : AppTokens.light);
    final bg = tokens.background;
    final cardBg = tokens.surface;
    final border = tokens.border;
    final ink = tokens.textMain;
    final muted = tokens.textSub;
    final accent = isDark ? tokens.primary : theme.colorScheme.primary;
    final onAccent = isDark ? tokens.background : theme.colorScheme.onPrimary;
    final success = tokens.success;

    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: border, width: 0.9)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Konfirmasi Pembayaran',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                      if (widget.subtitle != null)
                        Text(
                          widget.subtitle!,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _loading ? null : () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: muted),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Payment method card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: accent.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.account_balance_wallet_rounded,
                      color: accent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.paymentMethodLabel,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        if (widget.paymentMethodBalance != null)
                          Text(
                            'Saldo tersedia: ${formatRupiahCorporate(widget.paymentMethodBalance!)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.onChangePaymentMethod != null)
                    TextButton(
                      onPressed: _loading ? null : widget.onChangePaymentMethod,
                      child: Text(
                        'Ubah',
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // Koin toggle card (1 Koin = Rp1)
            if (widget.availableCoins > 0)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.stars_rounded,
                      color: const Color(0xFFF59E0B),
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Tukarkan ${widget.availableCoins} Koin (-${formatRupiahCorporate(widget.availableCoins.clamp(0, _beforeCoins))})',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Switch.adaptive(
                      value: _useCoins,
                      activeColor: accent,
                      onChanged: _loading
                          ? null
                          : (v) => setState(() => _useCoins = v),
                    ),
                  ],
                ),
              ),
            // Voucher selector row ("Makin hemat pakai voucher")
            InkWell(
              onTap: _loading
                  ? null
                  : () async {
                      if (widget.onTapVoucher != null) {
                        widget.onTapVoucher!();
                        return;
                      }
                      final picked = await Navigator.push<Map<String, dynamic>>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => MyVouchersScreen(
                            selectionMode: true,
                            initialCategory: widget.voucherCategory,
                            appliedUserVoucherId: widget.appliedUserVoucherId,
                            subtotalForCheck: widget.subtotal,
                          ),
                        ),
                      );
                      if (picked != null && mounted) {
                        final preview = VoucherBackendService.calculatePreviewDiscount(
                          discountType: (picked['discountType'] ?? 'FIXED').toString(),
                          discountValue: (picked['discountValue'] as num?)?.toInt() ?? 0,
                          maxDiscount: (picked['maxDiscount'] as num?)?.toInt(),
                          subtotal: widget.subtotal,
                        );
                        setState(() {
                          _selectedVoucherCode = picked['voucherCode']?.toString();
                          _selectedVoucherDiscount = preview;
                        });
                      }
                    },
              borderRadius: BorderRadius.circular(16),
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _selectedVoucherCode != null ? const Color(0xFF1565C0) : border,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.confirmation_num_rounded,
                      color: Color(0xFF1565C0),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _selectedVoucherCode != null
                            ? 'Voucher $_selectedVoucherCode terpasang'
                            : 'Makin hemat pakai voucher',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _selectedVoucherCode != null ? const Color(0xFF1565C0) : ink,
                        ),
                      ),
                    ),
                    if (_effectiveDiscount > 0)
                      Text(
                        '-${formatRupiahCorporate(_effectiveDiscount)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: success,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 18, color: muted),
                  ],
                ),
              ),
            ),
            // Pricing summary card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border),
              ),
              child: Column(
                children: [
                  _row('Subtotal (${widget.title})', formatRupiahCorporate(widget.subtotal), ink, muted),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Biaya Admin',
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                      ),
                      if (widget.adminFee == 0 && widget.normalAdminFee > 0) ...[
                        Text(
                          formatRupiahCorporate(widget.normalAdminFee),
                          style: TextStyle(
                            fontSize: 12,
                            color: muted,
                            decoration: TextDecoration.lineThrough,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Gratis',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: success,
                          ),
                        ),
                      ] else
                        Text(
                          widget.adminFee == 0
                              ? 'Gratis'
                              : formatRupiahCorporate(widget.adminFee),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: widget.adminFee == 0 ? success : ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                  if (_effectiveDiscount > 0) ...[
                    const SizedBox(height: 8),
                    _row(
                      _selectedVoucherCode != null
                          ? 'Diskon Voucher ($_selectedVoucherCode)'
                          : 'Diskon Promo',
                      '-${formatRupiahCorporate(_effectiveDiscount)}',
                      success,
                      muted,
                    ),
                  ],
                  if (_coinsUsed > 0) ...[
                    const SizedBox(height: 8),
                    _row(
                      'Potongan Koin',
                      '-${formatRupiahCorporate(_coinsUsed)}',
                      success,
                      muted,
                    ),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Divider(height: 1, color: border),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Total Bayar',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                      ),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: _totalPay.toDouble(),
                          end: _totalPay.toDouble(),
                        ),
                        duration: const Duration(milliseconds: 280),
                        builder: (_, val, __) => Text(
                          formatRupiahCorporate(val.round()),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Anti-double-click CTA
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _loading ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                child: _loading
                    ? SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: onAccent,
                        ),
                      )
                    : Text(
                        'Bayar ${formatRupiahCorporate(_totalPay)}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, Color valueColor, Color labelColor) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: labelColor),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: valueColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Timeline Tracker status transaksi PPOB:
/// `Dibuat → Diproses Operator → Berhasil`
class CorporateTransactionTimeline extends StatelessWidget {
  const CorporateTransactionTimeline({
    super.key,
    required this.currentStep,
    this.steps = const ['Dibuat', 'Diproses Operator', 'Berhasil'],
  });

  /// 0 = Dibuat, 1 = Diproses Operator, 2 = Berhasil
  final int currentStep;
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeColor = isDark ? const Color(0xFFD4AF37) : theme.colorScheme.primary;
    final doneColor = isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final idleColor = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final ink = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFFA8B6CC) : const Color(0xFF64748B);

    return Row(
      children: [
        for (int i = 0; i < steps.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: i < currentStep
                        ? doneColor
                        : (i == currentStep ? activeColor : idleColor),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    i < currentStep
                        ? Icons.check_rounded
                        : (i == currentStep
                            ? Icons.hourglass_top_rounded
                            : Icons.circle_outlined),
                    size: 14,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  steps[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight:
                        i <= currentStep ? FontWeight.w700 : FontWeight.w500,
                    color: i <= currentStep ? ink : muted,
                  ),
                ),
              ],
            ),
          ),
          if (i < steps.length - 1)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.only(bottom: 18),
                color: i < currentStep ? doneColor : idleColor,
              ),
            ),
        ],
      ],
    );
  }
}
