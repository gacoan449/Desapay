import '../services/hybrid_backend_service.dart';

/// Server-side admin operations. Firebase ID tokens are supplied by the
/// Supabase client's accessToken callback and verified by the Edge Function.
class AdminOperationsBackendService {
  AdminOperationsBackendService._();

  static Future<Map<String, dynamic>> invoke(
    String action, [
    Map<String, dynamic> arguments = const {},
  ]) async {
    if (!HybridBackendService.isConfigured) {
      throw StateError('Backend administrasi belum dikonfigurasi.');
    }
    final response = await HybridBackendService.client.functions.invoke(
      'admin-operations',
      body: {'action': action, ...arguments},
    );
    if (response.status < 200 || response.status >= 300 || response.data is! Map) {
      final error = response.data is Map ? response.data['error'] : null;
      throw StateError(error?.toString() ?? 'Respons backend administrasi tidak valid.');
    }
    return Map<String, dynamic>.from(response.data as Map);
  }
}
