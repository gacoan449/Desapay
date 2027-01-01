import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/sahabat_stream_event.dart';
import '../streaming/sahabat_sse_parser.dart';

class SahabatRequestException implements Exception {
  const SahabatRequestException(this.statusCode, this.safeMessage,
      {this.code = '', this.missingScopes = const <String>[]});
  final int statusCode;
  final String safeMessage;
  final String code;
  final List<String> missingScopes;
  @override
  String toString() => safeMessage;
}

class DesapayEdgeProvider {
  DesapayEdgeProvider({required this.supabaseUrl, required this.publishableKey,
    required this.tokenProvider, http.Client? client})
      : _client = client ?? http.Client();
  final String supabaseUrl;
  final String publishableKey;
  final Future<String> Function() tokenProvider;
  final http.Client _client;

  Stream<SahabatStreamEvent> streamMessage({
    required Map<String, Object?> payload,
    required bool payg,
    required Completer<void> abort,
  }) async* {
    final token = await tokenProvider();
    final endpoint = payg ? 'sahabat-desapay-payg' : 'sahabat-desapay';
    final request = http.AbortableRequest('POST',
      Uri.parse('$supabaseUrl/functions/v1/$endpoint'), abortTrigger: abort.future);
    request.headers.addAll({'apikey': publishableKey, 'Authorization': 'Bearer $token',
      'Content-Type': 'application/json', 'Accept': 'text/event-stream'});
    request.body = jsonEncode(payload);
    http.StreamedResponse response;
    try {
      response = await _client.send(request);
    } on http.RequestAbortedException {
      return;
    } catch (_) {
      throw const SahabatRequestException(0, 'Koneksi terputus sebelum jawaban diterima.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final raw = await response.stream.bytesToString();
      var safe = response.statusCode == 401 ? 'Sesi login berakhir. Silakan masuk kembali.'
        : response.statusCode == 402 ? 'Saldo belum mencukupi untuk permintaan ini.'
        : response.statusCode == 403 ? 'Izin akses konektor perlu diperiksa di Plugin Hub.'
        : response.statusCode == 429 ? 'Permintaan terlalu cepat. Coba beberapa saat lagi.'
        : response.statusCode >= 500 ? 'Layanan Sahabat sedang mengalami gangguan.'
        : 'Permintaan belum dapat diproses.';
      var errorCode = '';
      var missingScopes = <String>[];
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final data = Map<String, dynamic>.from(decoded);
          errorCode = (data['error'] ?? data['code'] ?? '').toString();
          final missing = data['missing_scopes'] ?? data['missing'];
          if (missing is List) missingScopes = missing.map((value) => value.toString()).toList();
          if (data['message'] is String && response.statusCode < 500) {
            safe = data['message'].toString();
          }
        }
      } catch (_) {}
      throw SahabatRequestException(response.statusCode, safe,
        code: errorCode, missingScopes: missingScopes);
    }
    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    if (!contentType.contains('text/event-stream')) {
      final raw = await response.stream.bytesToString();
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final data = Map<String, dynamic>.from(decoded);
          yield StructuredStreamEvent('response', data);
          yield TerminalStreamEvent.done(data);
          return;
        }
      } catch (_) {}
      throw const SahabatRequestException(502, 'Respons Sahabat tidak dapat dibaca.');
    }
    var receivedFirstByte = false;
    final guarded = response.stream.map((chunk) {
      if (chunk.isNotEmpty) receivedFirstByte = true;
      return chunk;
    });
    try {
      await for (final event in SahabatSseParser.parse(guarded)) {
        yield event;
        if (event is TerminalStreamEvent) break;
      }
    } catch (_) {
      // Never replay a POST after any SSE byte; server-side usage may already be held.
      if (receivedFirstByte) {
        throw const SahabatRequestException(502,
          'Koneksi terputus saat jawaban berjalan. Tidak ada pengiriman ulang otomatis; lanjutkan melalui run yang tersedia.');
      }
      throw const SahabatRequestException(0, 'Koneksi gagal. Silakan coba kembali.');
    }
  }

  void close() => _client.close();
}
