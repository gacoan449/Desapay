import 'package:flutter/material.dart';

import 'my_vouchers_screen.dart';

/// Backward-compatible wrapper routing legacy VoucherSayaScreen callers to MyVouchersScreen.
class VoucherSayaScreen extends StatelessWidget {
  const VoucherSayaScreen({super.key, this.initialCategory = 'ALL', this.highlightCode});

  final String initialCategory;
  final String? highlightCode;

  @override
  Widget build(BuildContext context) {
    return MyVouchersScreen(
      initialCategory: initialCategory,
      highlightCode: highlightCode,
    );
  }
}
