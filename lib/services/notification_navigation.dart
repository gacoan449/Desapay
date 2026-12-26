import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../screens/notifikasi/notifikasi_screen.dart';
import 'desapay_sound_service.dart';

class NotificationNavigation {
  NotificationNavigation._();

  static final navigatorKey = GlobalKey<NavigatorState>();
  static final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  static RemoteMessage? _pendingOpen;
  static RemoteMessage? _pendingForeground;

  static void openFromMessage(RemoteMessage message) {
    final navigator = navigatorKey.currentState;
    if (navigator == null) {
      _pendingOpen = message;
      return;
    }
    final category = (message.data['category'] ?? message.data['type'] ?? '').toString();
    final isPromoInfo = const {'announcement', 'pengumuman', 'promo', 'voucher'}.contains(category);
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => NotifikasiScreen(initialTab: isPromoInfo ? 1 : 0),
      ),
    );
  }

  static void showForegroundMessage(RemoteMessage message) {
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null) {
      _pendingForeground = message;
      return;
    }
    DesaPaySoundService.instance.playNotifBrand();
    final title = message.notification?.title ?? 'Notifikasi DesaPay';
    final body = message.notification?.body ?? 'Ada informasi baru untuk Anda.';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 3),
              Text(body, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ),
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'BUKA',
            onPressed: () => openFromMessage(message),
          ),
        ),
      );
  }

  static void flushPending() {
    final foreground = _pendingForeground;
    _pendingForeground = null;
    if (foreground != null) showForegroundMessage(foreground);

    final opened = _pendingOpen;
    _pendingOpen = null;
    if (opened != null) openFromMessage(opened);
  }
}
