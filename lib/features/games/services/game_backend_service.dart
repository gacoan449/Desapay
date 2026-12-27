import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/user_facing_error.dart';

class GameBackendService {
  static final _db = FirebaseFirestore.instance;
  static final _random = Random.secure();
  static String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  static String _newRequestId() =>
      List.generate(32, (_) => _random.nextInt(16).toRadixString(16)).join();

  static Stream<DocumentSnapshot<Map<String, dynamic>>> profile() {
    return _db.collection('users').doc(_uid).snapshots();
  }

  static const List<Map<String, dynamic>> _builtInGames = [
    {
      'id': 'mancing',
      'title': 'Mancing di Kali Desa',
      'description': 'Lempar kail, tunggu sambaran, dan tarik ikan.',
      'template': 'mancing',
      'rewardPerTap': 5,
      'dailyLimit': 40,
      'enabled': true,
    },
    {
      'id': 'desamart',
      'title': 'DesaMart',
      'description': 'Layani pembeli dan kembangkan lapak sayur.',
      'template': 'desamart',
      'rewardPerTap': 5,
      'dailyLimit': 100,
      'enabled': true,
    },
    {
      'id': 'lumbung_padi',
      'title': 'Lumbung Padi Desa',
      'description': 'Rawat sawah sampai panen gabah menjadi koin.',
      'template': 'lumbung_padi',
      'rewardPerTap': 5,
      'dailyLimit': 60,
      'enabled': true,
    },
  ];

  static Stream<List<Map<String, dynamic>>> games() async* {
    yield _builtInGames;
    try {
      await for (final snapshot in _db.collection('desapay_games').snapshots()) {
        final remote = {
          for (final doc in snapshot.docs) doc.id: {'id': doc.id, ...doc.data()},
        };
        final merged = <Map<String, dynamic>>[];
        for (final game in _builtInGames) {
          final id = game['id'] as String;
          final override = remote.remove(id);
          if (override?['enabled'] == false) continue;
          merged.add({...game, if (override != null) ...override, 'id': id});
        }
        merged.addAll(remote.values.where((game) => game['enabled'] == true));
        yield merged;
      }
    } catch (_) {
      yield _builtInGames;
    }
  }

  static Future<Map<String, dynamic>> action(String action, Map<String, dynamic> payload) async {
    if (_uid.isEmpty) throw StateError('Silakan login untuk bermain.');
    final token = await FirebaseAuth.instance.currentUser!.getIdToken(true);
    final requestPayload = <String, dynamic>{...payload};
    if (action == 'award' || action == 'checkin') {
      final explicitKey = requestPayload['idempotency_key']?.toString().trim();
      final legacyKey = requestPayload['requestId']?.toString().trim();
      final key = explicitKey != null && explicitKey.isNotEmpty
          ? explicitKey
          : legacyKey != null && legacyKey.isNotEmpty
              ? legacyKey
              : _newRequestId();
      requestPayload['idempotency_key'] = key;
      requestPayload.putIfAbsent('requestId', () => key);
    } else if (action == 'redeem' || action == 'cancel_redeem') {
      requestPayload.putIfAbsent('requestId', _newRequestId);
    }
    late final dynamic response;
    try {
      response = await Supabase.instance.client.functions.invoke(
        'desapay-games',
        headers: {'Authorization': 'Bearer $token'},
        body: {'action': action, ...requestPayload},
      );
    } catch (error) {
      throw StateError(UserFacingError.message(error, fallback: 'Layanan game sedang mengalami kendala. Silakan coba lagi.'));
    }
    final data = response.data;
    if (response.status < 200 || response.status >= 300 || data is! Map || data['ok'] != true) {
      final detail = data is Map ? (data['error'] ?? 'game_operation_failed') : 'game_operation_failed';
      throw StateError(UserFacingError.message(StateError(detail.toString()), fallback: 'Layanan game sedang mengalami kendala. Silakan coba lagi.'));
    }
    return Map<String, dynamic>.from(data);
  }

  static Future<Map<String, dynamic>> award(String gameId, int baseReward, {String reason = 'play'}) =>
      action('award', {'gameId': gameId, 'baseReward': baseReward, 'reason': reason});

  static Future<Map<String, dynamic>> checkIn() => action('checkin', const {});
  static Future<Map<String, dynamic>> wallet() => action('wallet', const {});
  static Future<List<Map<String, dynamic>>> voucherCatalog() async {
    final result = await action('catalog', const {});
    final rows = result['vouchers'];
    if (rows is! List) return const [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<Map<String, dynamic>> redeem(String voucherId) =>
      action('redeem', {'voucherId': voucherId});

  static Stream<List<Map<String, dynamic>>> redemptions() async* {
    try {
      final result = await action('history', const {});
      final rows = result['redemptions'];
      if (rows is! List) {
        yield const [];
        return;
      }
      yield rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
    } catch (_) {
      yield const [];
    }
  }
}
