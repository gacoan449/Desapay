import 'package:desapay/services/hybrid_backend_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HybridBackendService.validateFirebaseMessagingConfig', () {
    test('accepts matching Android appId and messagingSenderId', () {
      final error = HybridBackendService.validateFirebaseMessagingConfig(
        projectId: 'desapay-9918f',
        appId: '1:123456789012:android:abcdef1234567890',
        messagingSenderId: '123456789012',
      );
      expect(error, isNull);
    });

    test('rejects mismatched project number between appId and senderId', () {
      final error = HybridBackendService.validateFirebaseMessagingConfig(
        projectId: 'desapay-9918f',
        appId: '1:999888777666:android:abcdef1234567890',
        messagingSenderId: '123456789012',
      );
      expect(error, 'firebase_sender_id_mismatch');
    });

    test('rejects empty projectId, senderId, or appId', () {
      expect(
        HybridBackendService.validateFirebaseMessagingConfig(
          projectId: '',
          appId: '1:123456789012:android:abcdef1234567890',
          messagingSenderId: '123456789012',
        ),
        'missing_firebase_project_id',
      );
      expect(
        HybridBackendService.validateFirebaseMessagingConfig(
          projectId: 'desapay-9918f',
          appId: '1:123456789012:android:abcdef1234567890',
          messagingSenderId: ' ',
        ),
        'missing_firebase_sender_id',
      );
      expect(
        HybridBackendService.validateFirebaseMessagingConfig(
          projectId: 'desapay-9918f',
          appId: '',
          messagingSenderId: '123456789012',
        ),
        'missing_firebase_app_id',
      );
    });

    test('rejects malformed appId', () {
      final error = HybridBackendService.validateFirebaseMessagingConfig(
        projectId: 'desapay-9918f',
        appId: 'invalid-app-id',
        messagingSenderId: '123456789012',
      );
      expect(error, 'invalid_firebase_app_id');
    });
  });
}
