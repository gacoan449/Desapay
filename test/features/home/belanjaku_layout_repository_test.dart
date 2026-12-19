import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/home/repositories/belanjaku_layout_repository.dart';

Map<String, dynamic> _layout(String title) => {
  'bannerTitle': title,
  'bannerSubtitle': 'Deskripsi',
  'primaryColor': '#0756D8',
  'accentColor': '#0798EA',
  'sections': ['banner','categories','vouchers','products'],
  'enabledSections': ['banner','products'],
};

void main() {
  group('BelanjakuLayoutRepository fallback order', () {
    test('published Supabase layout wins over cache and Firestore', () async {
      var cacheRead = false;
      var firestoreRead = false;
      final repo = BelanjakuLayoutRepository(
        loadLive: () async => _layout('Live Supabase'),
        loadCache: () async { cacheRead = true; return jsonEncode(_layout('Cache')); },
        firestoreLayouts: () async* { firestoreRead = true; yield _layout('Firestore'); },
      );
      final result = await repo.watchLayout().first;
      expect(result['bannerTitle'], 'Live Supabase');
      expect(cacheRead, isFalse);
      expect(firestoreRead, isFalse);
    });

    test('cache is used when live layout is missing', () async {
      var firestoreRead = false;
      final repo = BelanjakuLayoutRepository(
        loadLive: () async => null,
        loadCache: () async => jsonEncode(_layout('Cache')),
        firestoreLayouts: () async* { firestoreRead = true; yield _layout('Firestore'); },
      );
      final result = await repo.watchLayout().first;
      expect(result['bannerTitle'], 'Cache');
      expect(firestoreRead, isFalse);
    });

    test('Firestore is used after invalid live and corrupt cache', () async {
      final repo = BelanjakuLayoutRepository(
        loadLive: () async => {'sections': 'broken'},
        loadCache: () async => '{invalid-json',
        firestoreLayouts: () async* { yield _layout('Firestore fallback'); },
      );
      final result = await repo.watchLayout().first;
      expect(result['bannerTitle'], 'Firestore fallback');
    });

    test('malformed sources safely return defaults', () async {
      final repo = BelanjakuLayoutRepository(
        loadLive: () async => {'sections': 'broken'},
        loadCache: () async => 'not-json',
        firestoreLayouts: () async* { yield {'sections': 9}; },
      );
      final result = await repo.watchLayout().first;
      expect(result['sections'], ['banner','categories','vouchers','products']);
    });
  });
}
