import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_tokens.dart';
import '../../services/voucher_backend_service.dart';

enum CouponCardActionState {
  claim,
  use,
  applied,
  exhausted,
  expired,
}

/// Kartu Tiket Kupon korporat biru-putih DesaPay dengan perforasi gerigi.
class CouponTicketCard extends StatelessWidget {
  const CouponTicketCard({
    super.key,
    required this.code,
    required this.title,
    required this.category,
    required this.discountType,
    required this.discountValue,
    required this.actionState,
    this.maxDiscount,
    this.minSpend = 0,
    this.quotaTotal = 0,
    this.quotaClaimed = 0,
    this.expiresAt,
    this.isNew = false,
    this.isLimitedBadge = false,
    this.terms = '',
    this.loading = false,
    this.highlighted = false,
    this.onAction,
  });

  final String code;
  final String title;
  final String category; // ALL, BELANJAKU, PPOB, AI
  final String discountType; // PERCENT, FIXED
  final int discountValue;
  final int? maxDiscount;
  final int minSpend;
  final int quotaTotal;
  final int quotaClaimed;
  final DateTime? expiresAt;
  final bool isNew;
  final bool isLimitedBadge;
  final String terms;
  final CouponCardActionState actionState;
  final bool loading;
  final bool highlighted;
  final VoidCallback? onAction;

  int get _quotaRemaining =>
      quotaTotal > 0 ? math.max(0, quotaTotal - quotaClaimed) : 0;

  bool get _isLowQuota =>
      quotaTotal > 0 && (_quotaRemaining <= 5 || _quotaRemaining / quotaTotal <= 0.2);

  bool get _isDisabled =>
      actionState == CouponCardActionState.exhausted ||
      actionState == CouponCardActionState.expired;

  _CategoryVisual get _visual {
    switch (category.trim().toUpperCase()) {
      case 'BELANJAKU':
        return const _CategoryVisual(
          label: 'BELANJAKU',
          color: Color(0xFF1E40AF),
          icon: Icons.shopping_bag_rounded,
        );
      case 'PPOB':
        return const _CategoryVisual(
          label: 'PPOB &\nTAGIHAN',
          color: Color(0xFF0277BD),
          icon: Icons.bolt_rounded,
        );
      case 'AI':
        return const _CategoryVisual(
          label: 'SAHABAT AI',
          color: Color(0xFF283593),
          icon: Icons.auto_awesome_rounded,
        );
      default:
        return const _CategoryVisual(
          label: 'SEMUA\nKATEGORI',
          color: Color(0xFF1565C0),
          icon: Icons.confirmation_num_rounded,
        );
    }
  }

  String get _headline {
    final type = discountType.trim().toUpperCase();
    if (type == 'PERCENT') {
      final cap = (maxDiscount != null && maxDiscount! > 0)
          ? ' s.d. ${VoucherBackendService.formatRupiah(maxDiscount!)}'
          : '';
      return 'Diskon $discountValue%$cap';
    }
    if (type == 'FREE_ADMIN_FEE') return 'Gratis Biaya Admin';
    if (type == 'CASHBACK') {
      return 'Cashback ${VoucherBackendService.formatRupiah(discountValue)}';
    }
    return 'Diskon ${VoucherBackendService.formatRupiah(discountValue)}';
  }

  String get _expiryLabel {
    if (expiresAt == null) return 'Promo berlaku terbatas';
    final now = DateTime.now();
    final diff = expiresAt!.difference(now);
    if (diff.isNegative) return 'Sudah kedaluwarsa';
    if (diff.inHours < 24) {
      final hours = math.max(1, diff.inHours);
      return 'Berlaku dalam: $hours jam';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    return 'Berakhir ${expiresAt!.day} ${months[expiresAt!.month - 1]} ${expiresAt!.year}';
  }

  void _showTermsSheet(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = theme.extension<AppTokens>() ??
        (isDark ? AppTokens.dark : AppTokens.light);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: tokens.border)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Syarat & Ketentuan Voucher',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: tokens.textMain,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _headline,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _visual.color,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: tokens.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kode Voucher',
                            style: TextStyle(fontSize: 11, color: tokens.textSub),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            code,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                              color: tokens.textMain,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: code));
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Kode $code disalin.')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Salin'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                terms.trim().isNotEmpty
                    ? terms.trim()
                    : '• Berlaku untuk minimal belanja ${VoucherBackendService.formatRupiah(minSpend)}.\n'
                        '• Kuota promo terbatas dan tidak dapat diuangkan.\n'
                        '• Potongan dihitung otomatis oleh sistem saat checkout.\n'
                        '• Jika transaksi gagal atau dibatalkan sebelum dibayar, voucher akan dikembalikan.',
                style: TextStyle(fontSize: 12.5, height: 1.5, color: tokens.textSub),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1565C0),
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Mengerti'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton() {
    const primaryBlue = Color(0xFF1565C0);
    if (loading) {
      return const SizedBox(
        width: 82,
        height: 32,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: primaryBlue),
          ),
        ),
      );
    }

    switch (actionState) {
      case CouponCardActionState.claim:
        return SizedBox(
          height: 32,
          child: FilledButton(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              backgroundColor: primaryBlue,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            child: const Text('Klaim'),
          ),
        );
      case CouponCardActionState.use:
        return SizedBox(
          height: 32,
          child: OutlinedButton(
            onPressed: onAction,
            style: OutlinedButton.styleFrom(
              foregroundColor: primaryBlue,
              side: const BorderSide(color: primaryBlue, width: 1.2),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            child: const Text('Pakai'),
          ),
        );
      case CouponCardActionState.applied:
        return Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF00897B).withOpacity(0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF00897B)),
          ),
          alignment: Alignment.center,
          child: const Text(
            'Terpasang ✓',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF00897B),
            ),
          ),
        );
      case CouponCardActionState.exhausted:
      case CouponCardActionState.expired:
        return Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: Colors.grey.withOpacity(0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            actionState == CouponCardActionState.exhausted
                ? 'Kuota Habis'
                : 'Kedaluwarsa',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.grey,
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = theme.extension<AppTokens>() ??
        (isDark ? AppTokens.dark : AppTokens.light);
    final notchColor = isDark ? tokens.background : const Color(0xFFF4F6F9);
    final blockColor = _isDisabled ? Colors.grey.shade500 : _visual.color;
    final cardBorder = highlighted
        ? const Color(0xFF1565C0)
        : tokens.border.withOpacity(isDark ? 0.8 : 0.7);

    return Opacity(
      opacity: _isDisabled ? 0.68 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cardBorder, width: highlighted ? 1.5 : 0.9),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: const Color(0xFF0F172A).withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: IntrinsicHeight(
            child: Stack(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Left category color block + vertical perforation notches
                    SizedBox(
                      width: 96,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ColoredBox(
                              color: blockColor,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(_visual.icon, color: Colors.white, size: 24),
                                    const SizedBox(height: 6),
                                    Text(
                                      _visual.label,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        height: 1.2,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: 6,
                            child: CustomPaint(
                              painter: _PerforationPainter(color: notchColor),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Right white card body
                    Expanded(
                      child: ColoredBox(
                        color: tokens.surface,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (isLimitedBadge || (_isLowQuota && !_isDisabled)) ...[
                                      Container(
                                        margin: const EdgeInsets.only(bottom: 4),
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF57C00).withOpacity(0.14),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: const Text(
                                          'Terbatas',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFF57C00),
                                          ),
                                        ),
                                      ),
                                    ],
                                    Text(
                                      _headline,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.textMain,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      minSpend > 0
                                          ? 'Min. Blj ${VoucherBackendService.formatRupiah(minSpend)}'
                                          : 'Tanpa minimal belanja',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: tokens.textSub,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    if (quotaTotal > 0 && !_isDisabled && (_isLowQuota || isLimitedBadge)) ...[
                                      const SizedBox(height: 6),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(999),
                                        child: LinearProgressIndicator(
                                          value: (quotaClaimed / quotaTotal).clamp(0.0, 1.0),
                                          minHeight: 4,
                                          backgroundColor: const Color(0xFFF57C00).withOpacity(0.16),
                                          color: const Color(0xFFF57C00),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Tersisa $_quotaRemaining kuota',
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFF57C00),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Icon(Icons.schedule_rounded, size: 12, color: tokens.textSub),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            _expiryLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 10.5, color: tokens.textSub),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        InkWell(
                                          onTap: () => _showTermsSheet(context),
                                          child: const Text(
                                            'S&K',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF1565C0),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              _buildActionButton(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                // Diagonal "Baru" ribbon (top-right)
                if (isNew && !_isDisabled)
                  Positioned(
                    top: 7,
                    right: -22,
                    child: Transform.rotate(
                      angle: math.pi / 4,
                      child: Container(
                        width: 72,
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        color: const Color(0xFF00897B),
                        alignment: Alignment.center,
                        child: const Text(
                          'Baru',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryVisual {
  const _CategoryVisual({
    required this.label,
    required this.color,
    required this.icon,
  });

  final String label;
  final Color color;
  final IconData icon;
}

class _PerforationPainter extends CustomPainter {
  const _PerforationPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const radius = 3.5;
    const spacing = 11.0;
    for (double y = spacing / 2; y < size.height; y += spacing) {
      canvas.drawCircle(Offset(0, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PerforationPainter oldDelegate) =>
      oldDelegate.color != color;
}
