import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/sahabat_memory_item.dart';

class SahabatMemoryClient {
  SahabatMemoryClient({required this.supabaseUrl, required this.publishableKey,
    required this.tokenProvider, http.Client? client}) : _client = client ?? http.Client();
  final String supabaseUrl, publishableKey;
  final Future<String> Function() tokenProvider;
  final http.Client _client;

  Future<List<SahabatMemoryItem>> list() async {
    final data = await _call({'action': 'list'});
    final rows = data['items'] ?? data['memories'];
    return rows is List ? rows.whereType<Map>()
      .map((v) => SahabatMemoryItem.fromJson(Map<String, dynamic>.from(v))).toList()
      : <SahabatMemoryItem>[];
  }
  Future<SahabatMemoryItem?> upsert(SahabatMemoryItem item) async {
    final data = await _call({'action': 'upsert', ...item.toJson()});
    final row = data['item'];
    return row is Map ? SahabatMemoryItem.fromJson(Map<String, dynamic>.from(row)) : item;
  }
  Future<void> delete(String id) async { await _call({'action': 'delete', 'id': id}); }

  Future<Map<String, dynamic>> _call(Map<String, Object?> body) async {
    final token = await tokenProvider();
    final request = http.Request('POST', Uri.parse('$supabaseUrl/functions/v1/sahabat-memory'))
      ..headers.addAll({'apikey': publishableKey, 'Authorization': 'Bearer $token',
        'Content-Type': 'application/json', 'Accept': 'application/json'})
      ..body = jsonEncode(body);
    try {
      final response = await _client.send(request);
      final result = await http.Response.fromStream(response);
      if (result.statusCode < 200 || result.statusCode >= 300) {
        throw StateError(result.statusCode == 401 ? 'Sesi login berakhir.'
          : result.statusCode == 403 ? 'Akses memori tidak diizinkan.'
          : result.statusCode == 429 ? 'Batas memori tercapai.'
          : 'Memori belum dapat diproses.');
      }
      final decoded = jsonDecode(result.body);
      if (decoded is! Map) throw StateError('Respons memori tidak valid.');
      return Map<String, dynamic>.from(decoded);
    } catch (error) {
      if (error is StateError) rethrow;
      throw StateError('Layanan memori tidak dapat dihubungi.');
    }
  }
  void close() => _client.close();
}
