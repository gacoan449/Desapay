import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/services/firestore_service.dart';

void main() {
  group('FirestoreService pricing helpers', () {
    test('member levels map to canonical Silver/Gold/Platinum/Diamond', () {
      expect(FirestoreService.normalisasiLevelMember('gold'), 'Gold');
      expect(FirestoreService.normalisasiLevelMember('PLATINUM'), 'Platinum');
      expect(FirestoreService.normalisasiLevelMember('Diamond'), 'Diamond');
      expect(FirestoreService.normalisasiLevelMember('unknown'), 'Silver');
      expect(FirestoreService.normalisasiLevelMember(null), 'Silver');
    });

    test('catalog fallback preserves stored member price when callable is absent', () {
      final product = <String, dynamic>{
        'sku': 'SKU-1',
        'sellingPrice': 10000,
        'memberPrices': {'Silver': 10000, 'Gold': 9500, 'Platinum': 9000, 'Diamond': 8500},
      };
      FirestoreService.terapkanHargaKatalogItem(product, 'Gold', null);
      expect(product['sellingPrice'], 9500);
      expect(product['selling_price'], 9500);
    });

    test('resolved catalog price replaces fallback and availability', () {
      final product = <String, dynamic>{'sku': 'SKU-2', 'sellingPrice': 10000};
      FirestoreService.terapkanHargaKatalogItem(product, 'Diamond', {
        'memberPrices': {'Silver': 12000, 'Gold': 11500, 'Platinum': 11000, 'Diamond': 10500},
        'providerAvailable': true,
        'active': true,
      });
      expect(product['sellingPrice'], 10500);
      expect(product['providerAvailable'], isTrue);
      expect(product['active'], isTrue);
    });
  });
}
