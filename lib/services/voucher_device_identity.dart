import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Random per-installation identifier used only for best-effort voucher abuse
/// throttling. It is not a hardware identifier and can be reset by reinstalling.
class VoucherDeviceIdentity {
  static const _storageKey = 'desapay_voucher_device_key';

  static Future<String> getKey() async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(_storageKey);
    if (existing != null && RegExp(r'^[a-f0-9]{64}$').hasMatch(existing)) {
      return existing;
    }
    final random = Random.secure();
    final key = List<int>.generate(32, (_) => random.nextInt(256))
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    await preferences.setString(_storageKey, key);
    return key;
  }
}
