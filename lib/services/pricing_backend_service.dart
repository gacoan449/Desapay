import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Pricing/catalog Edge Function client. Firebase ID tokens are sent explicitly;
/// the Edge Function validates Firebase RS256/JWKS and never trusts client roles.
class PricingBackendService {
  PricingBackendService._();

  static const Map<String, String> _actions = {
    'adminSyncDigiflazzProducts': 'sync_products',
    'adminListPricingProducts': 'admin_list_products',
    'getCatalogPrices': 'catalog_prices',
    'adminPreviewPricing': 'preview_pricing',
    'adminApplyPricing': 'apply_pricing',
    'adminRollbackPricing': 'rollback_pricing',
    'adminSetProductActive': 'set_product_active',
    'adminUpdateProductDisplay': 'update_product_display',
    'adminSetSkuMargin': 'set_sku_margin',
    'adminPreviewProductImport': 'preview_product_import',
    'adminApplyProductImport': 'apply_product_import',
    'adminListPriceHistory': 'list_price_history',
  };

  static Future<dynamic> call(
    String callableName,
    Map<String, dynamic> data,
  ) async {
    final action = _actions[callableName];
    if (action == null) {
      throw ArgumentError.value(callableName, 'callableName', 'Unknown pricing action');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Login diperlukan.');
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Firebase ID token tidak tersedia.');
    }
    final response = await Supabase.instance.client.functions.invoke(
      'pricing',
      headers: {'Authorization': 'Bearer $idToken'},
      body: {'action': action, 'data': data},
    );
    final payload = response.data;
    if (response.status < 200 || response.status >= 300) {
      final message = payload is Map && payload['error'] != null
          ? payload['error'].toString()
          : 'pricing_http_${response.status}';
      throw StateError(message);
    }
    return payload;
  }
}
