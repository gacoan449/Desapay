import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/home/models/home_block.dart';
import 'package:desapay/features/home/repositories/home_layout_repository.dart';

Map<String, dynamic> _layout(String type) => {
  'version': 7,
  'live': {'blocks': [
    {'id': 'one', 'type': type, 'enabled': true, 'order': 1, 'config': {}},
  ]},
};

void main() {
  group('HomeLayoutRepository fallback order', () {
    test('Supabase live wins over cache and Firestore', () async {
      var cacheRead = false;
      var firestoreRead = false;
      final repository = HomeLayoutRepository(
        loadLive: () async => _layout('menu_grid'),
        loadCache: () async { cacheRead = true; return jsonEncode(_layout('saldo_card')); },
        firestoreLayouts: () async* { firestoreRead = true; yield _layout('banner_carousel'); },
      );
      final result = await repository.watchLayout().first;
      expect(result.blocks.single.type, 'menu_grid');
      expect(cacheRead, isFalse);
      expect(firestoreRead, isFalse);
    });

    test('valid cache is used when Supabase is unavailable', () async {
      var firestoreRead = false;
      final repository = HomeLayoutRepository(
        loadLive: () async => null,
        loadCache: () async => jsonEncode(_layout('saldo_card')),
        firestoreLayouts: () async* { firestoreRead = true; yield _layout('banner_carousel'); },
      );
      final result = await repository.watchLayout().first;
      expect(result.blocks.single.type, 'saldo_card');
      expect(firestoreRead, isFalse);
    });

    test('Firestore is used after missing live and corrupt cache', () async {
      final repository = HomeLayoutRepository(
        loadLive: () async => null,
        loadCache: () async => '{broken-json',
        firestoreLayouts: () async* { yield _layout('banner_carousel'); },
      );
      final result = await repository.watchLayout().first;
      expect(result.blocks.single.type, 'banner_carousel');
    });

    test('bad live and cache fall back to Firestore then default', () async {
      final repository = HomeLayoutRepository(
        loadLive: () async => {'live': {'blocks': 'not-a-list'}},
        loadCache: () async => 'not-json',
        firestoreLayouts: () async* { yield null; },
      );
      final result = await repository.watchLayout().first;
      expect(result.blocks, isNotEmpty);
      expect(result.blocks.first.type, 'saldo_card');
    });

    test('unknown block types are ignored without crashing', () {
      final parsed = HomeLayout.fromMap(_layout('unknown_injected_block'));
      expect(parsed.blocks, isEmpty);
      expect(HomeLayout.defaultLayout().blocks, isNotEmpty);
    });
  });
}
