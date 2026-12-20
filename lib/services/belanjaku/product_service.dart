import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/belanjaku/product_model.dart';

class BelanjakuProductService {
  BelanjakuProductService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _products =>
      _db.collection('belanjaku_products');

  Stream<List<BelanjakuProduct>> watchActiveProducts() {
    return _products
        .where('isActive', isEqualTo: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(BelanjakuProduct.fromDocument)
              .toList(growable: false),
        );
  }

  Stream<List<BelanjakuProduct>> watchCategory(String category) {
    return _products
        .where('isActive', isEqualTo: true)
        .where('category', isEqualTo: category)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(BelanjakuProduct.fromDocument)
              .toList(growable: false),
        );
  }
}
