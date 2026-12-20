import 'package:cloud_firestore/cloud_firestore.dart';

class BelanjakuDeliveryAreaService {
  BelanjakuDeliveryAreaService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  Stream<List<Map<String, dynamic>>> watchActiveAreas() {
    return _db
        .collection('belanjaku_delivery_areas')
        .where('isActive', isEqualTo: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(
                (document) => <String, dynamic>{
                  'id': document.id,
                  ...document.data(),
                },
              )
              .toList(growable: false),
        );
  }
}
