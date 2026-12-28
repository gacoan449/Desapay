import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Menu layanan yang dapat diatur dari koleksi Firestore `home_menus`.
class HomeMenu {
  const HomeMenu({
    required this.id,
    required this.title,
    required this.iconKey,
    required this.badgeColor,
    required this.iconColor,
    required this.target,
    required this.order,
    this.enabled = true,
    this.imageUrl,
    this.highlight,
    this.startAt,
    this.endAt,
  });

  final String id;
  final String title;
  final String iconKey;
  final Color badgeColor;
  final Color iconColor;
  final String target;
  final int order;
  final bool enabled;
  final String? imageUrl;
  final String? highlight;
  final DateTime? startAt;
  final DateTime? endAt;

  bool isAvailableAt(DateTime now) =>
      (startAt == null || !now.isBefore(startAt!)) &&
      (endAt == null || !now.isAfter(endAt!));

  factory HomeMenu.fromMap(Map<String, dynamic> data, {String? documentId}) {
    final id = (data['id'] is String ? data['id'] as String : documentId)?.trim();
    final title = data['title'];
    final target = data['target'];
    if (id == null || id.isEmpty || title is! String || title.trim().isEmpty ||
        target is! String || target.trim().isEmpty) {
      throw const FormatException('Menu memerlukan id, title, dan target.');
    }
    final imageUrl = data['imageUrl'] is String ? (data['imageUrl'] as String).trim() : null;
    if (imageUrl != null && imageUrl.isNotEmpty) {
      final imageUri = Uri.tryParse(imageUrl);
      if (imageUri == null || imageUri.scheme != 'https' || imageUri.host.isEmpty) {
        throw const FormatException('imageUrl menu harus HTTPS yang valid.');
      }
    }
    return HomeMenu(
      id: id,
      title: title.trim(),
      iconKey: data['iconKey'] is String ? data['iconKey'] as String : 'grid',
      badgeColor: _color(data['badgeColor'], const Color(0xFFEFF6FF)),
      iconColor: _color(data['iconColor'], const Color(0xFF0866D9)),
      target: target.trim(),
      order: data['order'] is num ? (data['order'] as num).toInt() : 0,
      enabled: data['enabled'] is bool ? data['enabled'] as bool : true,
      imageUrl: imageUrl,
      highlight: data['highlight'] is String && const {'HOT', 'BARU', 'PROMO'}.contains(data['highlight']) ? data['highlight'] as String : null,
      startAt: _parseSchedule(data['startAt']),
      endAt: _parseSchedule(data['endAt']),
    );
  }

  static DateTime? _parseSchedule(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static Color _color(Object? raw, Color fallback) {
    if (raw is! String) return fallback;
    var hex = raw.trim().replaceFirst('#', '');
    if (hex.length == 6) hex = 'FF$hex';
    final value = int.tryParse(hex, radix: 16);
    return value == null || hex.length != 8 ? fallback : Color(value);
  }
}

/// Data default mempertahankan daftar layanan yang sudah ada di beranda.
class HomeMenuDefaults {
  static const List<Map<String, dynamic>> data = [
    {'id':'belanjaku','title':'Belanjaku','iconKey':'shopping_cart','badgeColor':'#EAF3FF','iconColor':'#0866D9','target':'screen:belanjaku','order':0},
    {'id':'pulsa','title':'Pulsa','iconKey':'phone_android','badgeColor':'#EFF6FF','iconColor':'#0A55D6','target':'screen:pulsa','order':1},
    {'id':'paket-data','title':'Paket Data','iconKey':'wifi','badgeColor':'#F0FDF4','iconColor':'#16A34A','target':'ppob:Data','order':2},
    {'id':'telp-sms','title':'Telp & SMS','iconKey':'phone','badgeColor':'#FEF2F2','iconColor':'#DC2626','target':'ppob:Telpon dan SMS','order':3},
    {'id':'token-pln','title':'Token PLN','iconKey':'bolt','badgeColor':'#FFFBEB','iconColor':'#D97706','target':'ppob:PLN','order':4},
    {'id':'topup-game','title':'Top Up Game','iconKey':'sports_esports','badgeColor':'#FFF1F2','iconColor':'#E11D48','target':'ppob:Games','order':5},
    {'id':'voucher-game','title':'Voucher Game','iconKey':'gamepad','badgeColor':'#FAF5FF','iconColor':'#9333EA','target':'ppob:Voucher Game','order':6},
    {'id':'ewallet','title':'E-Wallet','iconKey':'wallet','badgeColor':'#F5F3FF','iconColor':'#7C3AED','target':'ppob:E-Money','order':7},
    {'id':'voucher','title':'Voucher','iconKey':'shopping_bag','badgeColor':'#FFF7ED','iconColor':'#EA580C','target':'ppob:Voucher Digital','order':8},
    {'id':'streaming','title':'Streaming','iconKey':'play','badgeColor':'#FEF2F2','iconColor':'#DC2626','target':'ppob:Streaming','order':9},
    {'id':'masa-aktif','title':'Masa Aktif','iconKey':'update','badgeColor':'#ECFEFF','iconColor':'#0891B2','target':'ppob:Masa Aktif','order':10},
    {'id':'aktivasi','title':'Aktivasi','iconKey':'qr','badgeColor':'#F1F5F9','iconColor':'#475569','target':'ppob:Aktivasi Voucher','order':11},
    {'id':'kartu-perdana','title':'Kartu Perdana','iconKey':'sim','badgeColor':'#EFF6FF','iconColor':'#2563EB','target':'ppob:Paket Perdana','order':12},
    {'id':'pln-pasca','title':'PLN Pasca','iconKey':'meter','badgeColor':'#FFFBEB','iconColor':'#D97706','target':'ppob:Pascabayar','order':13},
    {'id':'indihome','title':'IndiHome','iconKey':'router','badgeColor':'#F3F4F6','iconColor':'#111827','target':'ppob:IndiHome','order':14},
    {'id':'pdam','title':'PDAM','iconKey':'water','badgeColor':'#ECFEFF','iconColor':'#00C4FF','target':'ppob:PDAM','order':15},
    {'id':'bpjs','title':'BPJS','iconKey':'health','badgeColor':'#F0FDF4','iconColor':'#16A34A','target':'ppob:BPJS Kesehatan','order':16},
    {'id':'angsuran','title':'Angsuran','iconKey':'receipt','badgeColor':'#F1F5F9','iconColor':'#475569','target':'ppob:Multifinance','order':17},
    {'id':'hp-pasca','title':'HP Pasca','iconKey':'contact_phone','badgeColor':'#EFF6FF','iconColor':'#2563EB','target':'ppob:HP Pascabayar','order':18},
    {'id':'tv','title':'TV','iconKey':'tv','badgeColor':'#FAF5FF','iconColor':'#9333EA','target':'ppob:TV Berlangganan','order':19},
    {'id':'pbb','title':'PBB','iconKey':'account_balance','badgeColor':'#F0FDF4','iconColor':'#059669','target':'ppob:PBB','order':20},
    {'id':'gas','title':'Gas','iconKey':'fire','badgeColor':'#FFF7ED','iconColor':'#EA580C','target':'ppob:PGN','order':21},
    {'id':'samsat','title':'E-Samsat','iconKey':'car','badgeColor':'#F5F3FF','iconColor':'#7C3AED','target':'ppob:E-Samsat','order':22},
    {'id':'tiket','title':'Tiket','iconKey':'bus','badgeColor':'#FEF2F2','iconColor':'#DC2626','target':'ppob:Tiket Perjalanan','order':23},
    {'id':'game-desapay','title':'Mini Game','iconKey':'sports_esports','badgeColor':'#FFF1F2','iconColor':'#E11D48','target':'screen:game_center','order':24},
    {'id':'sahabat','title':'Sahabat AI','iconKey':'auto_awesome','badgeColor':'#EFF6FF','iconColor':'#125BC3','target':'screen:sahabat','order':25},
    {'id':'wallet-hub','title':'Dompet','iconKey':'wallet','badgeColor':'#F5F3FF','iconColor':'#7C3AED','target':'screen:wallet_hub','order':26},
    {'id':'semua','title':'Semua','iconKey':'grid','badgeColor':'#F1F5F9','iconColor':'#64748B','target':'screen:semua_layanan','order':27},
  ];

  static List<HomeMenu> build() => data
      .map((item) => HomeMenu.fromMap(item))
      .toList(growable: false);
}

class HomeMenuIconRegistry {
  static const Map<String, IconData> _icons = {
    'shopping_cart': Icons.shopping_cart_rounded,
    'phone_android': Icons.phone_android_rounded,
    'wifi': Icons.wifi_tethering_rounded,
    'phone': Icons.phone_in_talk_rounded,
    'bolt': Icons.bolt_rounded,
    'sports_esports': Icons.sports_esports_rounded,
    'gamepad': Icons.gamepad_rounded,
    'wallet': Icons.account_balance_wallet_rounded,
    'shopping_bag': Icons.shopping_bag_rounded,
    'play': Icons.play_circle_filled_rounded,
    'update': Icons.update_rounded,
    'qr': Icons.qr_code_scanner_rounded,
    'sim': Icons.sim_card_rounded,
    'meter': Icons.electric_meter_rounded,
    'router': Icons.router_rounded,
    'water': Icons.water_drop_rounded,
    'health': Icons.health_and_safety_rounded,
    'receipt': Icons.receipt_long_rounded,
    'contact_phone': Icons.contact_phone_rounded,
    'tv': Icons.tv_rounded,
    'account_balance': Icons.account_balance_rounded,
    'fire': Icons.local_fire_department_rounded,
    'car': Icons.directions_car_rounded,
    'bus': Icons.directions_bus_rounded,
    'auto_awesome': Icons.auto_awesome_rounded,
    'grid': Icons.grid_view_rounded,
  };

  static IconData resolve(String key) => _icons[key] ?? Icons.grid_view_rounded;
}
