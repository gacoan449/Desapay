import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/core/errors/user_facing_error.dart';

void main() {
  group('UserFacingError', () {
    test('maps daily check-in limit to a friendly Indonesian message', () {
      expect(
        UserFacingError.message(StateError('daily_limit_reached')),
        'Kamu sudah melakukan check-in hari ini. Kembali lagi besok, ya.',
      );
    });

    test('hides raw FunctionsHttpException payloads', () {
      final error = _FakeFunctionError();
      expect(
        UserFacingError.message(error),
        'Kamu sudah melakukan check-in hari ini. Kembali lagi besok, ya.',
      );
    });

    test('maps insufficient balance variants and expired session', () {
      const expected = 'Saldo tidak mencukupi. Periksa saldo lalu coba kembali.';
      expect(UserFacingError.message(StateError('insufficient_balance')), expected);
      expect(UserFacingError.message(StateError('insufficient_available_balance')), expected);
      expect(UserFacingError.message(StateError('insufficient_funds')), expected);
      expect(
        UserFacingError.message(StateError('jwt_expired')),
        'Sesi kamu telah berakhir. Silakan masuk kembali.',
      );
    });

    test('does not expose unknown technical exception text', () {
      expect(
        UserFacingError.message(StateError('PostgrestException P0001 rpc_failed')),
        'Terjadi kendala. Silakan coba lagi.',
      );
    });

    test('keeps safe Indonesian validation messages', () {
      expect(
        UserFacingError.message(StateError('Masukkan PIN lama 6 digit.')),
        'Masukkan PIN lama 6 digit.',
      );
    });
  });
}

class _FakeFunctionError implements Exception {
  final int status = 429;
  final Map<String, Object> details = {
    'ok': false,
    'error': 'daily_limit_reached',
  };

  @override
  String toString() =>
      'FunctionsHttpException(status: 429, details: {ok: false, error: daily_limit_reached})';
}
