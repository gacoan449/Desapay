import 'package:supabase_flutter/supabase_flutter.dart';

import 'hybrid_backend_service.dart';

/// Supabase Edge Function client for pricing/catalog actions.
/// Firebase ID tokens are attached by HybridBackendService's accessToken
/// provider and verified inside the Edge Function.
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

  static Future<dynamic> invokeLegacyName(
    String legacyName,
    Map<String, dynamic> data,
  ) async {
    final action = _actions[legacyName];
    if (action == null) {
      throw ArgumentError.value(legacyName, 'legacyName', 'Unknown pricing action');
    }
    if (!HybridBackendService.isConfigured) {
      throw StateError('Backend pricing Supabase belum dikonfigurasi.');
    }
    final response = await HybridBackendService.client.functions.invoke(
      'pricing',
      body: {'action': action, 'data': data},
    );
    if (response.status < 200 || response.status >= 300) {
      throw FunctionException(
        status: response.status,
        details: response.data,
        reasonPhrase: 'Pricing Edge Function request failed',
      );
    }
    return response.data;
  }
}
