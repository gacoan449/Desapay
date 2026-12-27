import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:desapay/features/home/repositories/home_layout_repository.dart';

const _cacheKey = 'desapay.home_layout.v1';

Map<String, dynamic> _layout(String type) => {
  'version': 7,
  'live': {'blocks': [
    {'id': 'one', 'type': type, 'enabled': true, 'order': 1, 'config': {}},
  ]},
};

class _FakeSnapshot extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeSnapshot(this._value);

  final Map<String, dynamic>? _value;

  @override
  bool get exists => _value != null;

  @override
  Map<String, dynamic>? data() => _value;
}

class _FakeFirestore extends Fake implements FirebaseFirestore {
  _FakeFirestore(this._stream);

  final Stream<DocumentSnapshot<Map<String, dynamic>>> _stream;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #collection) return _FakeCollection(_stream);
    return super.noSuchMethod(invocation);
  }
}

class _FakeCollection extends Fake implements CollectionReference<Map<String, dynamic>> {
  _FakeCollection(this._stream);

  final Stream<DocumentSnapshot<Map<String, dynamic>>> _stream;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #doc) return _FakeDocumentReference(_stream);
    return super.noSuchMethod(invocation);
  }
}

class _FakeDocumentReference extends Fake implements DocumentReference<Map<String, dynamic>> {
  _FakeDocumentReference(this._stream);

  final Stream<DocumentSnapshot<Map<String, dynamic>>> _stream;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #snapshots) return _stream;
    return super.noSuchMethod(invocation);
  }
}

Stream<DocumentSnapshot<Map<String, dynamic>>> _snapshot(Map<String, dynamic>? data) =>
    Stream<DocumentSnapshot<Map<String, dynamic>>>.value(_FakeSnapshot(data));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('HomeLayoutRepository cache and Firestore fallback', () {
    test('emits a valid cache before the latest Firestore layout', () async {
      SharedPreferences.setMockInitialValues({
        _cacheKey: jsonEncode(_layout('saldo_card')),
      });
      final repository = HomeLayoutRepository(
        firestore: _FakeFirestore(_snapshot(_layout('menu_grid'))),
      );

      final layouts = await repository.watchLayout().take(2).toList();
      expect(layouts, hasLength(2));
      expect(layouts[0].blocks.single.type, 'saldo_card');
      expect(layouts[1].blocks.single.type, 'menu_grid');
    });

    test('uses Firestore when no valid cache exists', () async {
      final repository = HomeLayoutRepository(
        firestore: _FakeFirestore(_snapshot(_layout('banner_carousel'))),
      );

      final result = await repository.watchLayout().first;
      expect(result.blocks.single.type, 'banner_carousel');
    });

    test('ignores corrupt cache and falls back to Firestore', () async {
      SharedPreferences.setMockInitialValues({_cacheKey: '{broken-json'});
      final repository = HomeLayoutRepository(
        firestore: _FakeFirestore(_snapshot(_layout('menu_grid'))),
      );

      final result = await repository.watchLayout().first;
      expect(result.blocks.single.type, 'menu_grid');
    });

    test('falls back to default layout when Firestore document is missing', () async {
      final repository = HomeLayoutRepository(
        firestore: _FakeFirestore(_snapshot(null)),
      );

      final result = await repository.watchLayout().first;
      expect(result.blocks, isNotEmpty);
      expect(result.blocks.first.type, 'saldo_card');
    });

    test('falls back to default layout when Firestore layout has no usable blocks', () async {
      final repository = HomeLayoutRepository(
        firestore: _FakeFirestore(_snapshot({'live': {'blocks': 'not-a-list'}})),
      );

      final result = await repository.watchLayout().first;
      expect(result.blocks, isNotEmpty);
      expect(result.blocks.first.type, 'saldo_card');
    });
  });
}
