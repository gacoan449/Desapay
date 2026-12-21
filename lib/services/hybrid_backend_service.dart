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
  static bool _supabaseInitialized = false;
  static bool _messagingListenersInitialized = false;
  static Future<void>? _initializeFuture;
  static Future<void>? _registrationInFlight;
  static String? _lastRegisteredUid;
  static DateTime? _lastRegisteredAt;
  static const Duration _registrationCooldown = Duration(minutes: 5);

  /// Non-sensitive device registration status for diagnostics/UI.
  /// Never stores FCM tokens, Firebase ID tokens, or API keys.
  static final ValueNotifier<String> registrationStatus = ValueNotifier<String>('idle');

  static const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const _supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured => _supabaseUrl.isNotEmpty && _supabasePublishableKey.isNotEmpty;
  static SupabaseClient get client => Supabase.instance.client;

  /// Validates that FirebaseOptions use a consistent project number across
  /// `appId` and `messagingSenderId`. Returns null when valid, or a short
  /// non-sensitive error code describing the mismatch.
  @visibleForTesting
  static String? validateFirebaseMessagingConfig({
    required String projectId,
    required String appId,
    required String messagingSenderId,
  }) {
    final trimmedProjectId = projectId.trim();
    final trimmedAppId = appId.trim();
    final trimmedSenderId = messagingSenderId.trim();
    if (trimmedProjectId.isEmpty) return 'missing_firebase_project_id';
    if (trimmedSenderId.isEmpty) return 'missing_firebase_sender_id';
    if (trimmedAppId.isEmpty) return 'missing_firebase_app_id';
    final parts = trimmedAppId.split(':');
    if (parts.length < 4 || parts[0] != '1') return 'invalid_firebase_app_id';
    if (parts[1] != trimmedSenderId) return 'firebase_sender_id_mismatch';
    return null;
  }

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
      registrationStatus.value = 'skipped_unconfigured';
      _initialized = true;
      return;
    }

    if (!_supabaseInitialized) {
      await Supabase.initialize(
        url: _supabaseUrl,
        publishableKey: _supabasePublishableKey,
        accessToken: () async => FirebaseAuth.instance.currentUser?.getIdToken(),
      );
      _supabaseInitialized = true;
    }

    await _authSubscription?.cancel();
    await _tokenSubscription?.cancel();
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) {
        unawaited(registerCurrentDevice(force: true));
      } else {
        _lastRegisteredUid = null;
        _lastRegisteredAt = null;
        registrationStatus.value = 'skipped_signed_out';
      }
    });
    _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((_) {
      unawaited(registerCurrentDevice(force: true));
    });
    _initialized = true;
    if (FirebaseAuth.instance.currentUser != null) {
      await _registerCurrentDevice();
    }
  }

  /// Public entry point used after login, startup, token refresh, and app resume.
  /// A single in-flight request prevents auth/token listeners from racing.
  static Future<void> registerCurrentDevice({bool force = false}) async {
    if (!isConfigured) {
      registrationStatus.value = 'skipped_unconfigured';
      debugPrint('FCM registration skipped: Supabase URL/key is not configured in this APK.');
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _lastRegisteredUid = null;
      _lastRegisteredAt = null;
      registrationStatus.value = 'skipped_signed_out';
      debugPrint('FCM registration skipped: no signed-in Firebase user.');
      return;
    }

    if (!_initialized) {
      try {
        await initialize();
      } catch (error, stack) {
        registrationStatus.value = 'error:supabase_init_failed';
        recordError(error, stack, reason: 'FCM registration aborted: Supabase initialization failed');
        return;
      }
      if (!_initialized || !_supabaseInitialized) return;
    }

    final registeredRecently = !force &&
        _lastRegisteredUid == user.uid &&
        _lastRegisteredAt != null &&
        DateTime.now().difference(_lastRegisteredAt!) < _registrationCooldown;
    if (registeredRecently) return;

    await (_registrationInFlight ??= _registerCurrentDevice().whenComplete(() {
      _registrationInFlight = null;
    }));
  }

  static Future<void> _registerCurrentDevice() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      registrationStatus.value = 'registering';

      try {
        final options = DefaultFirebaseOptions.currentPlatform;
        final configError = validateFirebaseMessagingConfig(
          projectId: options.projectId,
          appId: options.appId,
          messagingSenderId: options.messagingSenderId,
        );
        if (configError != null) {
          registrationStatus.value = 'error:$configError';
          debugPrint('FCM registration stopped: $configError.');
          return;
        }
      } on UnsupportedError {
        registrationStatus.value = 'error:unsupported_platform';
        debugPrint('FCM registration stopped: unsupported Firebase platform.');
        return;
      }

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
        registrationStatus.value = 'error:empty_fcm_token';
        debugPrint('FCM registration stopped: Firebase Messaging returned an empty device token.');
        return;
      }

      // Send the Firebase ID token explicitly. This Edge Function verifies
      // Firebase RS256 itself and does not accept a Supabase Auth JWT.
      final idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) {
        registrationStatus.value = 'error:missing_firebase_id_token';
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
        _lastRegisteredUid = user.uid;
        _lastRegisteredAt = DateTime.now();
        registrationStatus.value = 'registered';
        debugPrint('FCM device registration succeeded (HTTP ${response.status}, ${Platform.isIOS ? 'ios' : 'android'}).');
      } else {
        final serverError = data is Map && data['error'] != null
            ? data['error'].toString()
            : 'unexpected_response';
        registrationStatus.value = 'error:$serverError';
        debugPrint('FCM device registration returned HTTP ${response.status}: $serverError.');
      }
    } on FunctionException catch (error, stack) {
      final details = error.details;
      final serverError = details is Map && details['error'] != null
          ? details['error'].toString()
          : 'http_${error.status}';
      registrationStatus.value = 'error:$serverError';
      recordError(
        error,
        stack,
        reason: 'FCM device registration HTTP ${error.status} ($serverError)',
      );
    } on FirebaseException catch (error, stack) {
      registrationStatus.value = 'error:${error.code}';
      recordError(error, stack, reason: 'FCM device registration Firebase error (${error.code})');
    } catch (error, stack) {
      registrationStatus.value = 'error:registration_exception';
      recordError(error, stack, reason: 'FCM device registration failed');
    }
  }

  /// Call before FirebaseAuth.signOut() so the Firebase ID token is still available.
  static Future<void> unregisterCurrentDevice() async {
    _lastRegisteredUid = null;
    _lastRegisteredAt = null;
    if (!isConfigured || !_supabaseInitialized || FirebaseAuth.instance.currentUser == null) return;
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
      registrationStatus.value = 'skipped_signed_out';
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
    _lastRegisteredUid = null;
    _lastRegisteredAt = null;
    registrationStatus.value = 'idle';
  }
}
