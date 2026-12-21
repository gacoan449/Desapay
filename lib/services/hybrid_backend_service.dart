import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

import '../firebase_options.dart';
import 'notification_navigation.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

class HybridBackendService {
  HybridBackendService._();

  static StreamSubscription<User?>? _authSubscription;
  static StreamSubscription<String>? _tokenSubscription;
  static StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  static StreamSubscription<RemoteMessage>? _openedMessageSubscription;
  static bool _initialized = false;
  static bool _messagingListenersInitialized = false;
  static Future<void>? _initializeFuture;
  static Future<void>? _registrationInFlight;

  static const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const _supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured => _supabaseUrl.isNotEmpty && _supabasePublishableKey.isNotEmpty;
  static SupabaseClient get client => Supabase.instance.client;

  static Future<String> uploadStorageFile({
    required String bucket,
    required String path,
    required File file,
    required String contentType,
    bool public = false,
  }) async {
    final storage = client.storage.from(bucket);
    await storage.upload(
      path,
      file,
      fileOptions: FileOptions(contentType: contentType, upsert: true),
    );
    return public ? storage.getPublicUrl(path) : path;
  }

  static Future<String> createPrivateFileUrl(
    String path, {
    String bucket = 'user-files',
    int expiresInSeconds = 3600,
  }) {
    return client.storage.from(bucket).createSignedUrl(path, expiresInSeconds);
  }

  static String publicFileUrl(String bucket, String path) {
    return client.storage.from(bucket).getPublicUrl(path);
  }

  /// Crash reporting is intentionally local-only: Firebase Crashlytics is
  /// excluded so its missing Android component cannot block Firebase startup.
  static void recordError(Object error, StackTrace stack, {String? reason}) {
    debugPrint('[$reason] $error\n$stack');
  }

  static Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    return _initializeFuture ??= _initializeInternal().whenComplete(() {
      _initializeFuture = null;
    });
  }

  static Future<void> _initializeInternal() async {
    if (!_messagingListenersInitialized) {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      _foregroundMessageSubscription = FirebaseMessaging.onMessage.listen(
        NotificationNavigation.showForegroundMessage,
      );
      _openedMessageSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        NotificationNavigation.openFromMessage,
      );
      unawaited(FirebaseMessaging.instance.getInitialMessage().then((message) {
        if (message != null) NotificationNavigation.openFromMessage(message);
      }));
      _messagingListenersInitialized = true;
    }

    if (!isConfigured) {
      debugPrint('Supabase belum dikonfigurasi; listener FCM tetap aktif, registrasi perangkat dilewati.');
      _initialized = true;
      return;
    }

    await Supabase.initialize(
      url: _supabaseUrl,
      publishableKey: _supabasePublishableKey,
      accessToken: () async => FirebaseAuth.instance.currentUser?.getIdToken(),
    );

    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) unawaited(registerCurrentDevice());
    });
    _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((_) {
      unawaited(registerCurrentDevice());
    });
    _initialized = true;
    if (FirebaseAuth.instance.currentUser != null) {
      await registerCurrentDevice();
    }
  }

  /// Public entry point used after login as well as during app startup.
  /// A single in-flight request prevents auth/token listeners from racing.
  static Future<void> registerCurrentDevice() {
    if (!isConfigured) {
      debugPrint('FCM registration skipped: Supabase URL/key is not configured in this APK.');
      return Future<void>.value();
    }
    if (FirebaseAuth.instance.currentUser == null) {
      debugPrint('FCM registration skipped: no signed-in Firebase user.');
      return Future<void>.value();
    }
    return _registrationInFlight ??= _registerCurrentDevice().whenComplete(() {
      _registrationInFlight = null;
    });
  }

  static Future<void> _registerCurrentDevice() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final messaging = FirebaseMessaging.instance;
      await messaging.setAutoInitEnabled(true);
      try {
        final settings = await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        debugPrint('FCM notification authorization: ${settings.authorizationStatus.name}.');
      } catch (permissionError, permissionStack) {
        recordError(permissionError, permissionStack, reason: 'FCM notification permission request failed');
      }

      final token = await messaging.getToken();
      if (token == null || token.isEmpty) {
        debugPrint('FCM registration stopped: Firebase Messaging returned an empty device token.');
        return;
      }

      // Send the Firebase ID token explicitly. This Edge Function verifies
      // Firebase RS256 itself and does not accept a Supabase Auth JWT.
      final idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) {
        debugPrint('FCM registration stopped: Firebase ID token is unavailable.');
        return;
      }

      final response = await Supabase.instance.client.functions.invoke(
        'register-device',
        headers: {'Authorization': 'Bearer $idToken'},
        body: {'token': token, 'platform': Platform.isIOS ? 'ios' : 'android'},
      );

      final data = response.data;
      if (response.status >= 200 &&
          response.status < 300 &&
          data is Map &&
          data['registered'] == true) {
        debugPrint('FCM device registration succeeded (HTTP ${response.status}, ${Platform.isIOS ? 'ios' : 'android'}).');
      } else {
        debugPrint('FCM device registration returned HTTP ${response.status}: ${data is Map ? data['error'] : 'unexpected_response'}.');
      }
    } catch (error, stack) {
      recordError(error, stack, reason: 'FCM device registration failed');
    }
  }

  /// Call before FirebaseAuth.signOut() so the Firebase ID token is still available.
  static Future<void> unregisterCurrentDevice() async {
    if (!isConfigured || FirebaseAuth.instance.currentUser == null) return;
    try {
      final user = FirebaseAuth.instance.currentUser!;
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;
      final idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) return;
      await Supabase.instance.client.functions.invoke(
        'unregister-device',
        headers: {'Authorization': 'Bearer $idToken'},
        body: {'token': token},
      );
    } catch (error, stack) {
      recordError(error, stack, reason: 'FCM device unregistration failed');
    }
  }

  static Future<void> dispose() async {
    await _authSubscription?.cancel();
    await _tokenSubscription?.cancel();
    await _foregroundMessageSubscription?.cancel();
    await _openedMessageSubscription?.cancel();
    _authSubscription = null;
    _tokenSubscription = null;
    _foregroundMessageSubscription = null;
    _openedMessageSubscription = null;
    _initialized = false;
    _messagingListenersInitialized = false;
    _initializeFuture = null;
    _registrationInFlight = null;
  }
}
