import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../screens/belanjaku/belanjaku_home_screen.dart';
import '../../../screens/notifikasi/notifikasi_screen.dart';
import '../../../screens/ppob/ppob_generic_screen.dart';
import '../../../screens/ppob/semua_layanan_screen.dart';
import '../../../screens/pulsa/pulsa_screen.dart';
import '../../../screens/saldo/topup_saldo_screen.dart';

/// Resolver deeplink beranda. Target eksternal dibatasi ke HTTP(S).
class HomeDeepLink {
  const HomeDeepLink._();

  static Future<bool> open(BuildContext context, String target) async {
    final separator = target.indexOf(':');
    if (separator <= 0 || separator == target.length - 1) return false;
    final type = target.substring(0, separator).trim().toLowerCase();
    final value = target.substring(separator + 1).trim();
    if (value.isEmpty) return false;
    switch (type) {
      case 'ppob':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => PpobGenericScreen(kategori: value)));
        return true;
      case 'screen':
        switch (value.toLowerCase()) {
          case 'pulsa':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PulsaScreen()));
            return true;
          case 'belanjaku':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BelanjakuHomeScreen()));
            return true;
          case 'semua_layanan':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SemuaLayananScreen()));
            return true;
          case 'topup_saldo':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TopupSaldoScreen()));
            return true;
          case 'notifikasi':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotifikasiScreen()));
            return true;
          default:
            return false;
        }
      case 'url':
        final uri = Uri.tryParse(value);
        if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http') || uri.host.isEmpty) return false;
        return launchUrl(uri, mode: LaunchMode.externalApplication);
      case 'voucher':
        return false;
      default:
        return false;
    }
  }
}
