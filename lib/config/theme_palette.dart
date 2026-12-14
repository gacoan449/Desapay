import 'package:flutter/material.dart';

/// Parser warna tema yang dipakai konfigurasi Firestore dan cache lokal.
class ThemePalette {
  const ThemePalette({required this.primary, required this.secondary});

  final Color primary;
  final Color secondary;

  static Color? parseColor(Object? value) {
    if (value is! String) return null;
    var hex = value.trim();
    if (hex.startsWith('#')) hex = hex.substring(1);
    if (hex.startsWith('0x') || hex.startsWith('0X')) {
      hex = hex.substring(2);
    }
    if (hex.length == 6) hex = 'FF$hex';
    if (hex.length != 8) return null;
    final parsed = int.tryParse(hex, radix: 16);
    return parsed == null ? null : Color(parsed);
  }
}
