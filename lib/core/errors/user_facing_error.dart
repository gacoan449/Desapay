/// Converts backend/SDK exceptions into short, friendly Indonesian messages.
/// Keep raw exception details in logs only; never show them in customer UI.
class UserFacingError {
  UserFacingError._();

  static String message(Object error, {String fallback = 'Terjadi kendala. Silakan coba lagi.'}) {
    final raw = _extract(error).toLowerCase();
    final normalized = raw.replaceAll(RegExp(r'[^a-z0-9_]+'), '_');

    if (_has(normalized, ['daily_limit_reached', 'already_checked_in', 'checkin_already_done'])) {
      return 'Kamu sudah melakukan check-in hari ini. Kembali lagi besok, ya.';
    }
    if (_has(normalized, ['insufficient_coins', 'insufficient_coin'])) {
      return 'Koin kamu belum cukup untuk menyelesaikan permintaan ini.';
    }
    // Wallet RPC uses this more specific code when available Rupiah is below
    // the requested purchase amount. Keep it mapped to the same user message.
    if (_has(normalized, [
      'insufficient_balance',
      'insufficient_available_balance',
      'insufficient_funds',
      'insufficient_available_funds',
    ])) {
      return 'Saldo tidak mencukupi. Periksa saldo lalu coba kembali.';
    }
    if (_has(normalized, ['unauthorized', 'invalid_token', 'jwt_expired', 'session_expired'])) {
      return 'Sesi kamu telah berakhir. Silakan masuk kembali.';
    }
    if (_has(normalized, ['forbidden', 'permission_denied', 'not_admin'])) {
      return 'Kamu belum memiliki izin untuk melakukan tindakan ini.';
    }
    if (_has(normalized, ['game_unavailable', 'service_unavailable'])) {
      return 'Layanan sedang tidak tersedia. Silakan coba beberapa saat lagi.';
    }
    if (_has(normalized, ['voucher_not_found', 'voucher_unavailable'])) {
      return 'Voucher sudah tidak tersedia. Silakan pilih voucher lainnya.';
    }
    if (_has(normalized, ['already_redeemed', 'duplicate_request'])) {
      return 'Permintaan ini sudah tercatat. Periksa riwayat untuk melihat statusnya.';
    }
    if (_has(normalized, ['pin_locked', 'too_many_attempts'])) {
      return 'PIN terkunci sementara karena terlalu banyak percobaan. Silakan coba kembali nanti.';
    }
    if (_has(normalized, ['invalid_pin', 'pin_authorization_invalid'])) {
      return 'Verifikasi PIN tidak berhasil. Periksa PIN lalu coba kembali.';
    }
    if (_has(normalized, ['pin_not_set'])) {
      return 'Kamu belum membuat PIN transaksi. Buat PIN terlebih dahulu.';
    }
    if (_has(normalized, ['invalid_destination'])) {
      return 'Periksa kembali jenis tujuan, nama bank/e-wallet, dan nomor rekening atau akun.';
    }
    if (_has(normalized, ['account_not_active'])) {
      return 'Akun belum dapat digunakan untuk penarikan. Silakan hubungi layanan bantuan.';
    }
    if (_has(normalized, ['idempotency_conflict'])) {
      return 'Permintaan sebelumnya masih tercatat dengan data berbeda. Periksa riwayat penarikan.';
    }
    if (_has(normalized, ['wallet_account_not_found'])) {
      return 'Data saldo belum siap. Silakan coba kembali beberapa saat lagi.';
    }
    if (_has(normalized, ['network', 'socketexception', 'timeout', 'timed_out', 'connection'])) {
      return 'Koneksi sedang bermasalah. Periksa internet lalu coba kembali.';
    }
    if (_has(normalized, ['429', 'rate_limit', 'too_many_requests'])) {
      return 'Terlalu banyak permintaan dalam waktu singkat. Silakan tunggu sebentar.';
    }

    final cleaned = _extract(error)
        .replaceFirst(RegExp(r'^Bad state:\s*', caseSensitive: false), '')
        .trim();
    if (cleaned.isEmpty || _looksTechnical(cleaned)) return fallback;
    // Known, already-localized validation/business messages are safe to show.
    if (RegExp(r'[a-zA-Z]').hasMatch(cleaned) &&
        RegExp(r'^(Silakan|Masukkan|Periksa|Nominal|PIN|Koin|Saldo|Voucher|Permintaan|Transaksi|Layanan|Akun|Kode|Nomor|Tujuan|Check-in|Kamu|Sesi|Data|Jumlah|Pilih|Konfirmasi|Backend|Terjadi|Maaf|Pembayaran|Penarikan)', caseSensitive: false).hasMatch(cleaned)) {
      return cleaned;
    }
    return fallback;
  }

  static String _extract(Object error) {
    try {
      final dynamic value = error;
      final dynamic details = value.details;
      if (details is Map) {
        final candidate = details['error'] ?? details['message'] ?? details['details'];
        if (candidate != null) return candidate.toString();
      }
      final dynamic reason = value.reasonPhrase;
      if (reason is String && reason.isNotEmpty) return reason;
    } catch (_) {
      // Different SDK exception types expose different fields.
    }
    return error.toString();
  }

  static bool _has(String value, List<String> tokens) =>
      tokens.any((token) => value.contains(token));

  static bool _looksTechnical(String value) =>
      value.contains('exception') ||
      value.contains('functionshttp') ||
      value.contains('functionsexception') ||
      value.contains('status:') ||
      value.contains('details:') ||
      value.contains('http') ||
      value.contains('rpc_') ||
      value.contains('firebase_') ||
      value.contains('supabase_') ||
      value.contains('postgres') ||
      value.contains('p0001') ||
      value.contains('{') ||
      value.contains('}');
}
