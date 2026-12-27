import 'package:flutter_test/flutter_test.dart';

import '../../lib/services/postgres_coin_checkout_service.dart';

void main() {
  group('PostgresCoinCheckoutService', () {
    test('keeps the Supabase checkout feature disabled by default', () {
      expect(PostgresCoinCheckoutService.enabled, isFalse);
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
  });
}
