import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads and writes the legacy sahabat_threads_<uid> format without rewriting
/// message payloads, preserving older conversations and run metadata.
class SahabatThreadStore {
  SahabatThreadStore(this.uid);
  final String uid;
  String get storageKey => 'sahabat_threads_$uid';

  Future<List<Map<String, dynamic>>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded.whereType<Map>()
        .map((v) => Map<String, dynamic>.from(v)).toList() : [];
    } catch (_) { return []; }
  }

  Future<void> save(List<Map<String, dynamic>> threads) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(threads));
  }
}
