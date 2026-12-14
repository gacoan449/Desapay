import 'package:flutter/material.dart';
import '../../config/app_tokens.dart';
class BelanjakuAvailabilityBadge extends StatelessWidget {
  const BelanjakuAvailabilityBadge({super.key, required this.status});
  final String status;
  @override Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    final available = status == 'available'; final coming = status == 'coming_soon';
    final color = available ? tokens.success : coming ? tokens.warning : tokens.textSub;
    final label = available ? 'Stok tersedia' : coming ? 'Segera hadir' : 'Stok habis';
    return Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: color.withOpacity(.12), borderRadius: BorderRadius.circular(20)), child: Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)));
  }
}
