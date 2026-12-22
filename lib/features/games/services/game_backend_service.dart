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

  static Stream<List<Map<String, dynamic>>> games() {
    return _db.collection('desapay_games').where('enabled', isEqualTo: true)
      .snapshots().map((snap) => snap.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList());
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
    if (_postgresCoinWalletReadEnabled) {
      final value = await Supabase.instance.client.rpc('coin_wallet_snapshot', params: {'p_user_id': _uid});
      if (value is Map) return Map<String, dynamic>.from(value);
      throw StateError('Saldo koin PostgreSQL tidak dapat dibaca.');
    }
    return action('wallet', const {});
  }
  static Future<Map<String, dynamic>> redeem() => action('redeem', const {});

  static Stream<List<Map<String, dynamic>>> redemptions() => _db.collection('coin_redemptions')
    .where('uid', isEqualTo: _uid).snapshots()
    .map((snap) => snap.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList());
}
