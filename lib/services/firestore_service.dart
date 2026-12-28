import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FirestoreService {
  static final FirebaseFirestore db =
      FirebaseFirestore.instance;

  static final FirebaseFunctions functions =
      FirebaseFunctions.instanceFor(
    region: 'asia-southeast2',
  );

  static Future<Map<String, dynamic>> _invokePricing(
    Map<String, dynamic> payload,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Silakan login kembali.');
    }
    final token = await user.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw StateError('Token autentikasi tidak tersedia. Silakan login kembali.');
    }
    final response = await Supabase.instance.client.functions.invoke(
      'pricing',
      headers: {'Authorization': 'Bearer $token'},
      body: payload,
    );
    if (response.data is! Map) {
      throw StateError('Respons layanan pricing Supabase tidak valid.');
    }
    final data = Map<String, dynamic>.from(response.data as Map);
    if (response.status < 200 || response.status >= 300 || data['error'] != null) {
      throw StateError((data['error'] ?? 'pricing_operation_failed').toString());
    }
    return data;
  }

  static String normalisasiLevelMember(dynamic value) {
    switch ((value ?? 'Silver').toString().trim().toLowerCase()) {
      case 'gold': return 'Gold';
      case 'platinum': return 'Platinum';
      case 'diamond': return 'Diamond';
      default: return 'Silver';
    }
  }

  static Future<String> ambilLevelMember() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return 'Silver';
    try {
      final profile = await db.collection('users').doc(uid).get();
      return normalisasiLevelMember(profile.data()?['member']);
    } catch (_) {
      return 'Silver';
    }
  }

  static Future<List<Map<String, dynamic>>> terapkanHargaKatalog(
    List<Map<String, dynamic>> products,
    String memberLevel,
  ) async {
    final skus = products
        .map((product) => (product['sku'] ?? '').toString())
        .where((sku) => sku.isNotEmpty)
        .toList();
    final resolved = <String, Map<String, dynamic>>{};
    try {
      for (var offset = 0; offset < skus.length; offset += 150) {
        final chunk = skus.skip(offset).take(150).toList();
        final data = await _invokePricing({
          'action': 'catalog_prices',
          'skus': chunk,
        });
        final rows = data['items'];
        if (rows is List) {
          for (final row in rows.whereType<Map>()) {
            final item = Map<String, dynamic>.from(row);
            final sku = (item['sku'] ?? '').toString();
            if (sku.isNotEmpty) resolved[sku] = item;
          }
        }
      }
    } catch (_) {
      // Keep last-known Firestore prices if the live catalog-price call is unavailable.
    }
    for (final product in products) {
      final sku = (product['sku'] ?? '').toString();
      final item = resolved[sku];
      terapkanHargaKatalogItem(product, memberLevel, item);
    }
    products.removeWhere((product) =>
        product['active'] == false || product['providerAvailable'] == false);
    return products;
  }

  static Map<String, dynamic> terapkanHargaKatalogItem(
    Map<String, dynamic> product,
    String memberLevel,
    Map<String, dynamic>? resolvedItem,
  ) {
    if (resolvedItem == null) return terapkanHargaMember(product, normalisasiLevelMember(memberLevel));
    final prices = resolvedItem['memberPrices'];
    if (prices is Map) {
      final selected = prices[normalisasiLevelMember(memberLevel)];
      if (selected is num && selected > 0) {
        product['sellingPrice'] = selected;
        product['selling_price'] = selected;
      }
      product['memberPrices'] = prices;
    }
    product['providerAvailable'] = resolvedItem['providerAvailable'] == true;
    product['active'] = resolvedItem['active'] == true;
    return product;
  }

  static Map<String, dynamic> terapkanHargaMember(
    Map<String, dynamic> product,
    String memberLevel,
  ) {
    final prices = product['memberPrices'];
    if (prices is Map) {
      final selected = prices[memberLevel];
      if (selected is num && selected > 0) {
        product['sellingPrice'] = selected;
        product['selling_price'] = selected;
      }
    }
    return product;
  }

  // =========================================================
  // SETTINGS
  // =========================================================

  static Future<bool> ambilMaintenance() async {
    final doc =
        await db.collection('settings').doc('app').get();

    return doc.data()?['maintenance'] == true;
  }

  static Future<void> setMaintenance(bool value) async {
    await db.collection('settings').doc('app').set(
      {
        'maintenance': value,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  // =========================================================
  // PRODUCTS
  // =========================================================

  static Future<List<Map<String, dynamic>>>
      ambilSemuaProduk({int limit = 200}) async {
    final safeLimit = limit.clamp(1, 500);
    final memberLevel = await ambilLevelMember();
    final snap =
        await db.collection('products').limit(safeLimit).get();

    final result = snap.docs.map((doc) {
      final d =
          Map<String, dynamic>.from(
        doc.data(),
      );

      d['sku'] ??= doc.id;
      d['name'] ??= '-';
      d['category'] ??= '-';
      d['brand'] ??= '-';
      d['cost'] ??= 0;
      d['margin'] ??= 0;
      d['active'] = d['active'] == true;
      d['isTest'] = d['isTest'] == true;
      terapkanHargaMember(d, memberLevel);

      return d;
    }).toList();

    result.sort(
      (a, b) => (a['category'] ?? '')
          .toString()
          .compareTo(
            (b['category'] ?? '')
                .toString(),
          ),
    );

    await terapkanHargaKatalog(result, memberLevel);
    return result;
  }

  static Future<List<Map<String, dynamic>>>
      ambilProdukAktif({int limit = 200}) async {
    final safeLimit = limit.clamp(1, 500);
    final memberLevel = await ambilLevelMember();
    final snap = await db
        .collection('products')
        .where(
          'active',
          isEqualTo: true,
        )
        .limit(safeLimit)
        .get();

    final result = snap.docs.map((doc) {
      final d =
          Map<String, dynamic>.from(
        doc.data(),
      );

      d['sku'] ??= doc.id;
      d['name'] ??= '-';
      d['category'] ??= '-';
      d['brand'] ??= '-';
      d['cost'] ??= 0;
      d['margin'] ??= 0;
      d['active'] = true;
      d['isTest'] =
          d['isTest'] == true;
      terapkanHargaMember(d, memberLevel);

      return d;
    })
        .where(
          (produk) =>
              produk['isTest'] == false &&
              produk['providerAvailable'] != false,
        )
        .toList();

    result.sort((a, b) {
      final categoryCompare =
          (a['category'] ?? '')
              .toString()
              .compareTo(
                (b['category'] ?? '')
                    .toString(),
              );

      if (categoryCompare != 0) {
        return categoryCompare;
      }

      return (a['name'] ?? '')
          .toString()
          .compareTo(
            (b['name'] ?? '')
                .toString(),
          );
    });

    await terapkanHargaKatalog(result, memberLevel);
    result.removeWhere((produk) => produk['active'] != true || produk['providerAvailable'] == false);
    return result;
  }

  static Future<void> updateMargin(
    String sku,
    num margin,
  ) async {
    if (!margin.isFinite || margin < 0 || margin.roundToDouble() != margin) {
      throw ArgumentError('Margin harus berupa rupiah bulat dan tidak negatif.');
    }
    await _invokePricing({
      'action': 'set_sku_margin',
      'sku': sku,
      'margin': margin.toInt(),
    });
  }

  static Future<void> updateProductActive(
    String sku,
    bool active,
  ) async {
    await _invokePricing({
      'action': 'set_product_active',
      'sku': sku,
      'active': active,
    });
  }

  // =========================================================
  // TRANSACTIONS
  // =========================================================

  static Future<void> simpanTransaksi(
    Map<String, dynamic> trx,
  ) async {
    final ref =
        trx['ref_id']?.toString() ?? '';

    if (ref.isEmpty) {
      throw Exception('ref_id kosong');
    }

    await db
        .collection('transactions')
        .doc(ref)
        .set(
      {
        ...trx,
        'updatedAt':
            FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  static Future<List<Map<String, dynamic>>>
      ambilSemuaTransaksi() async {
    final snap = await db
        .collection('transactions')
        .orderBy(
          'createdAt',
          descending: true,
        )
        .limit(300)
        .get();

    return snap.docs.map((d) {
      final x =
          Map<String, dynamic>.from(
        d.data(),
      );

      x['docId'] = d.id;

      return x;
    }).toList();
  }

  // =========================================================
  // USERS
  // =========================================================

  static Future<List<Map<String, dynamic>>>
      ambilUsers() async {
    final snap =
        await db.collection('users')
            .limit(500)
            .get();

    return snap.docs.map((d) {
      final x =
          Map<String, dynamic>.from(
        d.data(),
      );

      x['id'] = d.id;
      x['balance'] ??= 0;
      x['kycStatus'] ??= 'BELUM';
      x['status'] ??= 'Aktif';

      return x;
    }).toList();
  }

  // =========================================================
  // UBAH SALDO USER - CLOUD FUNCTION
  // =========================================================
  //
  // Flutter hanya meminta perubahan.
  // Flutter TIDAK menulis users/{uid}.balance.
  //
  // Cloud Function:
  // adminAdjustBalance
  //
  // =========================================================

  static Future<void> ubahSaldoUser(
    String uid,
    num amount,
    String alasan, {
    String? idempotencyKey,
  }) async {
    final cleanUid = uid.trim();
    final cleanReason = alasan.trim();

    if (cleanUid.isEmpty) {
      throw Exception(
        'UID user tidak valid.',
      );
    }

    if (cleanReason.isEmpty) {
      throw Exception(
        'Alasan perubahan saldo wajib diisi.',
      );
    }

    if (amount == 0) {
      throw Exception(
        'Nominal perubahan saldo tidak boleh 0.',
      );
    }

    // Saldo harus berupa bilangan rupiah utuh.
    if (amount % 1 != 0) {
      throw Exception(
        'Nominal saldo harus berupa angka bulat.',
      );
    }

    final nominal = amount.toInt();
    final key = (idempotencyKey != null && idempotencyKey.trim().length >= 16)
        ? idempotencyKey.trim()
        : 'adj_${DateTime.now().microsecondsSinceEpoch}_${cleanUid.length}';

    try {
      final callable =
          functions.httpsCallable(
        'adminAdjustBalance',
      );

      await callable.call({
        'uid': cleanUid,
        'amount': nominal,
        'reason': cleanReason,
        'idempotencyKey': key,
      });
    } on FirebaseFunctionsException catch (e) {
      switch (e.code) {
        case 'unauthenticated':
          throw Exception(
            'Sesi login tidak valid. Silakan login kembali.',
          );

        case 'permission-denied':
          throw Exception(
            'Anda tidak memiliki hak akses admin.',
          );

        case 'not-found':
          throw Exception(
            'User tidak ditemukan.',
          );

        case 'invalid-argument':
          throw Exception(
            e.message ??
                'Data perubahan saldo tidak valid.',
          );

        case 'failed-precondition':
          throw Exception(
            e.message ??
                'Saldo tidak dapat diproses.',
          );

        case 'already-exists':
          throw Exception(
            e.message ??
                'Perubahan saldo sudah diproses.',
          );

        case 'aborted':
          throw Exception(
            'Transaksi saldo gagal karena konflik. Silakan coba lagi.',
          );

        case 'resource-exhausted':
          throw Exception(
            'Terlalu banyak permintaan. Silakan coba lagi.',
          );

        case 'unavailable':
          throw Exception(
            'Server sedang tidak tersedia. Silakan coba lagi.',
          );

        case 'internal':
          throw Exception(
            'Terjadi kesalahan internal server.',
          );

        default:
          throw Exception(
            e.message ??
                'Gagal memperbarui saldo.',
          );
      }
    } catch (e) {
      throw Exception(
        'Gagal mengubah saldo: $e',
      );
    }
  }

  // =========================================================
  // SALDO LIMIT
  // =========================================================

  static Future<void> setLimitSaldo({
    required String uid,
    required num limitSaldo,
  }) async {
    if (uid.trim().isEmpty) {
      throw Exception(
        'UID tidak valid.',
      );
    }

    if (limitSaldo < 0) {
      throw Exception(
        'Limit saldo tidak boleh negatif.',
      );
    }

    await db.collection('users').doc(uid).update({
      'saldoLimit': limitSaldo,
      'updatedAt':
          FieldValue.serverTimestamp(),
    });
  }

  static Future<void> setLimitSaldoBelumKyc(
    num limit,
  ) async {
    if (limit < 0) {
      throw Exception(
        'Limit tidak boleh negatif.',
      );
    }

    await db
        .collection('settings')
        .doc('balance')
        .set(
      {
        'limitUnverifiedKyc': limit,
        'updatedAt':
            FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  // =========================================================
  // KYC
  // =========================================================

  static Future<List<Map<String, dynamic>>>
      ambilKycPending() async {
    final snap = await db
        .collection('users')
        .where(
          'kycStatus',
          isEqualTo: 'PENDING',
        )
        .get();

    return snap.docs.map((d) {
      final x =
          Map<String, dynamic>.from(
        d.data(),
      );

      x['id'] = d.id;

      return x;
    }).toList();
  }

  static Future<void> prosesKyc(
    String uid,
    bool approve,
    String alasan,
  ) async {
    await db.collection('users').doc(uid).update({
      'kycStatus':
          approve ? 'APPROVED' : 'REJECTED',
      'kycReason': alasan,
      'kycReviewedAt':
          FieldValue.serverTimestamp(),
    });
  }

  // =========================================================
  // DEVICE MANAGEMENT
  // =========================================================

  static Future<List<Map<String, dynamic>>>
      ambilDevices() async {
    final snap =
        await db.collection('devices')
            .limit(500)
            .get();

    return snap.docs.map((d) {
      final x =
          Map<String, dynamic>.from(
        d.data(),
      );

      x['id'] = d.id;

      return x;
    }).toList();
  }

  static Future<void> blokirDevice(
    String id,
    bool blocked,
  ) async {
    await db
        .collection('devices')
        .doc(id)
        .update({
      'blocked': blocked,
      'updatedAt':
          FieldValue.serverTimestamp(),
    });
  }

  // =========================================================
  // MUTASI BANK
  // =========================================================

  static Future<List<Map<String, dynamic>>>
      ambilMutasiBank() async {
    final snap = await db
        .collection('bank_mutations')
        .orderBy(
          'createdAt',
          descending: true,
        )
        .limit(100)
        .get();

    return snap.docs.map((d) {
      final x =
          Map<String, dynamic>.from(
        d.data(),
      );

      x['id'] = d.id;

      return x;
    }).toList();
  }

  static Future<void> tandaiMutasi(
    String id,
    String status,
  ) async {
    await db
        .collection('bank_mutations')
        .doc(id)
        .update({
      'status': status,
      'processedAt':
          FieldValue.serverTimestamp(),
    });
  }

  // =========================================================
  // PENGUMUMAN
  // =========================================================

  static Future<void> tambahPengumuman({
    required String title,
    required String message,
    required bool active,
  }) async {
    await db.collection('announcements').add({
      'title': title,
      'message': message,
      'active': active,
      'createdAt':
          FieldValue.serverTimestamp(),
    });
  }

  static Future<List<Map<String, dynamic>>>
      ambilPengumuman() async {
    final snap = await db
        .collection('announcements')
        .orderBy(
          'createdAt',
          descending: true,
        )
        .limit(100)
        .get();

    return snap.docs.map((d) {
      final x =
          Map<String, dynamic>.from(
        d.data(),
      );

      x['id'] = d.id;

      return x;
    }).toList();
  }

  static Future<void> togglePengumuman(
    String id,
    bool active,
  ) async {
    await db
        .collection('announcements')
        .doc(id)
        .update({
      'active': active,
    });
  }

  // =========================================================
  // KEUNTUNGAN NETTO
  // =========================================================

  static Future<List<Map<String, dynamic>>>
      hitungProfitHariIni() async {
    final now = DateTime.now();

    final start = Timestamp.fromDate(
      DateTime(
        now.year,
        now.month,
        now.day,
      ),
    );

    final end = Timestamp.fromDate(
      DateTime(
        now.year,
        now.month,
        now.day + 1,
      ),
    );

    final snap = await db
        .collection('transactions')
        .where(
          'createdAt',
          isGreaterThanOrEqualTo: start,
        )
        .where(
          'createdAt',
          isLessThan: end,
        )
        .where(
          'status',
          isEqualTo: 'SUCCESS',
        )
        .get();

    double total = 0;

    for (final d in snap.docs) {
      final data = d.data();

      final margin =
          data['margin'] is num
              ? (data['margin'] as num)
                  .toDouble()
              : 0.0;

      final biaya =
          data['fee'] is num
              ? (data['fee'] as num)
                  .toDouble()
              : 0.0;

      total += margin - biaya;
    }

    return [
      {
        'date': now,
        'profit': total,
        'transactionCount':
            snap.docs.length,
      }
    ];
  }

  // =========================================================
  // DATA TEST
  // =========================================================

  static Future<void>
      hapusSemuaTransaksiTest() async {
    final snap = await db
        .collection('transactions')
        .where(
          'isTest',
          isEqualTo: true,
        )
        .get();

    const limit = 450;

    for (
      int start = 0;
      start < snap.docs.length;
      start += limit
    ) {
      final batch = db.batch();

      final end =
          start + limit > snap.docs.length
              ? snap.docs.length
              : start + limit;

      for (
        final doc
            in snap.docs.sublist(
              start,
              end,
            )
      ) {
        batch.delete(doc.reference);
      }

      await batch.commit();
    }
  }
}
