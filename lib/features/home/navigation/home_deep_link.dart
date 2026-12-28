import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../screens/belanjaku/belanjaku_home_screen.dart';
import '../../../screens/notifikasi/notifikasi_screen.dart';
import '../../../screens/ppob/ppob_generic_screen.dart';
import '../../../screens/pulsa/pulsa_screen.dart';
import '../../../screens/ppob/semua_layanan_screen.dart';
import '../../../screens/saldo/topup_saldo_screen.dart';
import '../../ai_chat/sahabat_desapay_page.dart';
import '../../games/game_center_page.dart';
import '../../wallet/wallet_hub_page.dart';

/// Resolver deeplink beranda. Host eksternal harus di-allowlist saat build:
/// --dart-define=DESAPAY_ALLOWED_LINK_HOSTS=example.com,help.example.com
const _allowedExternalHosts = String.fromEnvironment('DESAPAY_ALLOWED_LINK_HOSTS');

/// Host cocok secara exact; tidak menerima wildcard atau suffix palsu.
bool isAllowedExternalHomeLink(Uri uri, {required Set<String> allowedHosts}) {
  if (uri.scheme.toLowerCase() != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return false;
  }
  return allowedHosts.contains(uri.host.toLowerCase());
}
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
          case 'promo':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotifikasiScreen(initialTab: 1)));
            return true;
          case 'game_center':
          case 'games':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GameCenterPage()));
            return true;
          case 'sahabat':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SahabatDesaPayPage()));
            return true;
          case 'wallet_hub':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WalletHubPage()));
            return true;
          default:
            return false;
        }
      case 'url':
        final uri = Uri.tryParse(value);
        if (uri == null) return false;
        final allowedHosts = _allowedExternalHosts
            .split(',')
            .map((host) => host.trim().toLowerCase())
            .where((host) => host.isNotEmpty)
            .toSet();
        if (!isAllowedExternalHomeLink(uri, allowedHosts: allowedHosts)) {
          return false;
        }
        return launchUrl(uri, mode: LaunchMode.externalApplication);
      case 'voucher':
        return false;
      default:
        return false;
    }
  }
}
