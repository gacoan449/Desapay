// lib/screens/saldo/invoice_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'dart:async';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_tokens.dart';
import '../../services/tripay_service.dart';

class InvoiceScreen extends StatefulWidget {
  final TriPayInvoiceResult tripayData;

  const InvoiceScreen({
    super.key,
    required this.tripayData,
  });

  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  final TriPayService _service = TriPayService();
  Timer? _pollTimer;
  bool _refreshing = false;
  String _status = 'UNPAID';
  String? _statusError;

  @override
  void initState() {
    super.initState();
    _status = (widget.tripayData.status ?? 'UNPAID').toUpperCase();
    _pollTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && _isPending) _refreshStatus();
    });
  }

  bool get _isPending => !['SUCCESS', 'PAID', 'FAILED', 'EXPIRED'].contains(_status);

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    final merchantRef = widget.tripayData.merchantRef;
    if (_refreshing || merchantRef == null || merchantRef.isEmpty) return;
    setState(() { _refreshing = true; _statusError = null; });
    try {
      final latest = await _service.cekStatusInvoice(merchantRef);
      if (!mounted) return;
      setState(() { _status = (latest.status ?? _status).toUpperCase(); });
    } catch (error) {
      if (mounted) setState(() { _statusError = error.toString().replaceFirst('Bad state: ', ''); });
    } finally {
      if (mounted) setState(() { _refreshing = false; });
    }
  }

  Future<void> _openCheckout(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null || !['https', 'http'].contains(uri.scheme)) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _rupiah(int value) {
    return NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    ).format(value);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    final tripayData = widget.tripayData;
    final reference = tripayData.reference ?? tripayData.merchantRef ?? '-';
    final paymentName =
        tripayData.paymentMethod ?? 'Payment Gateway';
    final amount = tripayData.totalAmount ?? 0;
    final payCode = tripayData.paymentCode ?? '';
    final qrUrl = tripayData.qrUrl ?? '';
    final qrString = tripayData.qrString ?? '';

    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        title: Text(
          'Detail Pembayaran',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: tokens.primary,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Perbarui status pembayaran',
            onPressed: _refreshing ? null : _refreshStatus,
            icon: _refreshing
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            _buildInvoiceCard(
              tokens: tokens,
              paymentName: paymentName,
              amount: amount,
              reference: reference,
              status: _status,
            ),
            const SizedBox(height: 20),
            _buildPaymentCode(
              context,
              tokens: tokens,
              payCode: payCode,
              qrUrl: qrUrl,
              qrString: qrString,
            ),
            if ((tripayData.checkoutUrl ?? '').isNotEmpty) ...[
              const SizedBox(height: 14),
              SizedBox(width: double.infinity, child: ElevatedButton.icon(
                onPressed: () => _openCheckout(tripayData.checkoutUrl!),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Buka halaman pembayaran'),
              )),
            ],
            if (_statusError != null) Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_statusError!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
            ),
            const SizedBox(height: 24),
            _buildInstructions(tokens),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildInvoiceCard({
    required AppTokens tokens,
    required String paymentName,
    required int amount,
    required String reference,
    required String status,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment:
                MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  paymentName,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: tokens.warning
                      .withOpacity(0.1),
                  borderRadius:
                      BorderRadius.circular(100),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: status == 'SUCCESS' || status == 'PAID' ? tokens.success : status == 'FAILED' || status == 'EXPIRED' ? tokens.danger : tokens.warning,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          Divider(height: 32),
          Text(
            'Total Tagihan',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _rupiah(amount),
            style: TextStyle(
              color: tokens.primary,
              fontSize: 26,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(
            'Ref: $reference',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentCode(
    BuildContext context, {
    required AppTokens tokens,
    required String payCode,
    required String qrUrl,
    required String qrString,
  }) {
    if (qrUrl.isNotEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          children: [
            Text(
              'Pindai Kode QRIS',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.grey.shade200,
                  width: 2,
                ),
                borderRadius:
                    BorderRadius.circular(20),
              ),
              child: Image.network(
                qrUrl,
                width: 200,
                height: 200,
                fit: BoxFit.contain,
                errorBuilder:
                    (_, __, ___) => const SizedBox(
                  width: 200,
                  height: 200,
                  child: Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      size: 48,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (qrString.isNotEmpty)
              SelectableText(
                qrString,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.grey,
                ),
              ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Text(
            'Kode Bayar / Nomor Virtual Account',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          SelectableText(
            payCode.isEmpty ? '-' : payCode,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
              color: Colors.black87,
            ),
          ),
          if (payCode.isNotEmpty) ...[
            const SizedBox(height: 16),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    tokens.field,
                foregroundColor:
                    tokens.primary,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                Clipboard.setData(
                  ClipboardData(text: payCode),
                );

                ScaffoldMessenger.of(context)
                    .showSnackBar(
                  SnackBar(
                    content: Text(
                      'Kode berhasil disalin!',
                    ),
                    backgroundColor:
                        tokens.primary,
                    behavior:
                        SnackBarBehavior.floating,
                    shape:
                        RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(10),
                    ),
                  ),
                );
              },
              icon: Icon(
                Icons.copy_rounded,
                size: 16,
              ),
              label: Text(
                'Salin Kode',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInstructions(AppTokens tokens) {
    const instructions = [
      'Salin nomor Virtual Account atau kode pembayaran.',
      'Buka aplikasi Mobile Banking atau E-Wallet Anda.',
      'Pilih menu pembayaran atau Virtual Account.',
      'Masukkan nomor/kode pembayaran.',
      'Pastikan nominal pembayaran sesuai tagihan.',
      'Selesaikan pembayaran dan simpan bukti transaksi.',
      'Setelah pembayaran terkonfirmasi, saldo DesaPay akan dikreditkan otomatis.',
    ];

    return Column(
      crossAxisAlignment:
          CrossAxisAlignment.start,
      children: [
        Text(
          'Tata Cara Pembayaran',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius:
                BorderRadius.circular(16),
            border: Border.all(
              color: Colors.grey.shade200,
            ),
          ),
          child: ListView.builder(
            shrinkWrap: true,
            physics:
                const NeverScrollableScrollPhysics(),
            itemCount: instructions.length,
            itemBuilder: (context, index) {
              return Padding(
                padding:
                    const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin:
                          const EdgeInsets.only(
                        right: 12,
                        top: 2,
                      ),
                      padding:
                          const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: tokens.primary
                            .withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight:
                              FontWeight.w900,
                          color:
                              tokens.primary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        instructions[index],
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
