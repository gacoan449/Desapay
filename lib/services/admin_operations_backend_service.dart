import '../services/hybrid_backend_service.dart';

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
    if (response.data is! Map) {
      throw StateError('Respons backend administrasi tidak valid.');
    }
    return Map<String, dynamic>.from(response.data as Map);
  }
}
