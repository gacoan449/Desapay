import 'package:flutter_test/flutter_test.dart';

import '../../lib/services/pin_service.dart';
import '../../lib/services/postgres_coin_checkout_service.dart';

void main() {
  group('PostgresCoinCheckoutService', () {
    test('keeps PostgreSQL checkout and PIN migration disabled by default', () {
      expect(PostgresCoinCheckoutService.enabled, isFalse);
      expect(PinService.supabasePinEnabled, isFalse);
    });

    test('routes PIN through the same opt-in feature flag as coin checkout', () {
      expect(PinService.supabasePinEnabled, PostgresCoinCheckoutService.enabled);
    });

    test('explains how legacy Firebase-only PIN users should recover', () {
      expect(
        PostgresCoinCheckoutService.readableError(StateError('pin_not_set')),
        contains('Buat PIN baru'),
      );
    });

    test('uses a stable idempotency key for retries of the same order', () {
      const requestId = '0123456789abcdef0123456789abcdef';
      expect(
        PostgresCoinCheckoutService.idempotencyKey(requestId),
        'belanjaku:$requestId',
      );
      expect(
        PostgresCoinCheckoutService.idempotencyKey(requestId),
        PostgresCoinCheckoutService.idempotencyKey(requestId),
      );
    });

    test('generates a different key for a different checkout request', () {
      expect(
        PostgresCoinCheckoutService.idempotencyKey('request-order-a-0001'),
        isNot(PostgresCoinCheckoutService.idempotencyKey('request-order-b-0001')),
      );
    });

    test('caps selected coins by balance and configured purchase percentage', () {
      expect(
        PostgresCoinCheckoutService.maxUsableCoins(
          balance: 500,
          grossIdr: 100000,
          coinToIdrRate: 10,
          maxCoinUsagePercent: 20,
        ),
        500,
      );
      expect(
        PostgresCoinCheckoutService.maxUsableCoins(
          balance: 5000,
          grossIdr: 100000,
          coinToIdrRate: 10,
          maxCoinUsagePercent: 20,
        ),
        2000,
      );
      expect(
        PostgresCoinCheckoutService.maxUsableCoins(
          balance: 500,
          grossIdr: 100000,
          coinToIdrRate: 0,
          maxCoinUsagePercent: 20,
        ),
        0,
      );
    });
  });
}
