import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const bool _postgresCoinWalletReadEnabled = bool.fromEnvironment('POSTGRES_COIN_WALLET_READ_ENABLED', defaultValue: false);

class GameBackendService {
  static final _db = FirebaseFirestore.instance;
  static String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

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
    // Emit the three APK-bundled games immediately. Firestore is only an
    // optional source of admin overrides and additional game definitions.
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
      // Permission/network errors must never hide the built-in games.
      yield _builtInGames;
    }
  }

  static Future<Map<String, dynamic>> action(String action, Map<String, dynamic> payload) async {
    if (_uid.isEmpty) throw StateError('Silakan login untuk bermain.');
    final token = await FirebaseAuth.instance.currentUser!.getIdToken(true);
    final response = await Supabase.instance.client.functions.invoke(
      'desapay-games',
      headers: {'Authorization': 'Bearer $token'},
      body: {'action': action, ...payload},
    );
    final data = response.data;
    if (response.status < 200 || response.status >= 300 || data is! Map || data['ok'] != true) {
      throw StateError(data is Map ? (data['error'] ?? 'Operasi game gagal').toString() : 'Operasi game gagal.');
    }
    return Map<String, dynamic>.from(data);
  }

  static Future<Map<String, dynamic>> award(String gameId, int baseReward, {String reason = 'play'}) =>
    action('award', {'gameId': gameId, 'baseReward': baseReward, 'reason': reason});

  static Future<Map<String, dynamic>> checkIn() => action('checkin', const {});
  static Future<Map<String, dynamic>> wallet() async {
    if (_postgresCoinWalletReadEnabled) return action('wallet', const {});
    final snapshot = await _db.collection('users').doc(_uid).get();
    return {'ok': true, 'coinBalance': snapshot.data()?['coin_balance'] ?? 0};
  }
  static Future<Map<String, dynamic>> redeem() => action('redeem', const {});

  static Stream<List<Map<String, dynamic>>> redemptions() => _db.collection('coin_redemptions')
    .where('uid', isEqualTo: _uid).snapshots()
    .map((snap) => snap.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList());
}
