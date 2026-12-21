import 'package:supabase_flutter/supabase_flutter.dart';

class AppNotificationService {
  AppNotificationService._();

  static Future<Map<String, dynamic>> publish({
    required String category,
    required String title,
    required String body,
    required String idempotencyKey,
    bool showInInbox = false,
    bool sendPush = false,
    String routeTarget = 'notifications',
    String? targetUid,
  }) async {
    if (!showInInbox && !sendPush) {
      return {'sent': 0, 'failed': 0, 'skipped': true};
    }
    final response = await Supabase.instance.client.functions.invoke(
      'publish-notification',
      body: {
        'audience': targetUid == null ? 'global' : 'user',
        'targetUid': targetUid,
        'category': category,
        'title': title,
        'body': body,
        'routeTarget': routeTarget,
        'idempotencyKey': idempotencyKey,
        'showInInbox': showInInbox,
        'sendPush': sendPush,
      },
    );
    final data = response.data;
    if (data is! Map) throw StateError('Respons publisher notifikasi tidak valid.');
    return Map<String, dynamic>.from(data);
  }
}
