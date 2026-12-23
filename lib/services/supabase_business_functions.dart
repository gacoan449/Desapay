import 'package:supabase_flutter/supabase_flutter.dart';

import 'hybrid_backend_service.dart';
import '../core/errors/user_facing_error.dart';

class SupabaseBusinessFunctions {
  SupabaseBusinessFunctions._();

  static Future<Map<String, dynamic>> invoke(
    String functionName, {
    required String action,
    Map<String, dynamic> data = const {},
  }) async {
    if (!HybridBackendService.isConfigured) {
      throw StateError('Backend Supabase belum dikonfigurasi.');
    }
    await HybridBackendService.initialize();
    try {
      final response = await HybridBackendService.client.functions.invoke(
        functionName,
        body: <String, dynamic>{'action': action, 'data': data},
      );
      if (response.status < 200 || response.status >= 300) {
        final error = response.data is Map ? (response.data as Map)['error'] : null;
        throw StateError(error?.toString() ?? 'Permintaan backend ditolak (${response.status}).');
      }
      if (response.data is! Map) {
        throw StateError('Format respons backend tidak valid.');
      }
      return Map<String, dynamic>.from(response.data as Map);
    } on FunctionException catch (error) {
      final details = error.details;
      throw StateError(UserFacingError.message(error, fallback: 'Layanan sedang mengalami kendala. Silakan coba lagi.'));
    }
  }
}
