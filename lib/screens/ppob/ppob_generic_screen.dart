import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../config/app_tokens.dart';
import 'package:intl/intl.dart';

import '../../services/firestore_service.dart';
import '../../services/transaction_request_service.dart';
import '../../widgets/voucher_picker.dart';

class PpobGenericScreen extends StatefulWidget {
  final String kategori;
  final String? brandFilter;

  /// Loader injection for deterministic widget tests; production uses Firestore.
  final Future<List<Map<String, dynamic>>> Function()? productLoader;

  const PpobGenericScreen({
    super.key,
    required this.kategori,
    this.brandFilter,
    this.productLoader,
  });

  @override
  State<PpobGenericScreen> createState() => _PpobGenericScreenState();
}

class _PpobGenericScreenState extends State<PpobGenericScreen> {
  AppTokens get _tokens =>
      Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  final TextEditingController _nomorController =
      TextEditingController();

  final TextEditingController _searchController =
      TextEditingController();

  final FocusNode _nomorFocus = FocusNode();

  bool _isLoadingData = true;
  bool _isProcessingTransaction = false;
  bool _hasLoadError = false;

  String? _selectedSku;
  String _selectedBrand = 'Semua';

  Map<String, dynamic>? _selectedProductData;

  List<Map<String, dynamic>> _produkList = [];
  List<Map<String, dynamic>> _filteredProducts = [];

  List<String> _brands = ['Semua'];

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _transactionSubscription;

  @override
  void initState() {
    super.initState();

    _searchController.addListener(_filterProduk);
    _fetchProdukDariFirestore();
  }

  // ==========================================================
  // NORMALIZE
  // ==========================================================

  String _normalize(dynamic value) {
    if (value == null) return '';

    return value
        .toString()
        .toLowerCase()
        .trim()
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  // ==========================================================
  // PRODUCT HELPERS
  // ==========================================================

  String _productName(Map<String, dynamic> product) {
    return product['name']?.toString() ??
        product['nama']?.toString() ??
        product['product_name']?.toString() ??
        product['productName']?.toString() ??
        product['description']?.toString() ??
        '-';
  }

  String _productSku(Map<String, dynamic> product) {
    return product['sku']?.toString() ??
        product['buyer_sku_code']?.toString() ??
        product['buyerSkuCode']?.toString() ??
        product['code']?.toString() ??
        '';
  }

  String _productBrand(Map<String, dynamic> product) {
    return product['brand']?.toString() ??
        product['operator']?.toString() ??
        product['provider']?.toString() ??
        '';
  }

  String _productCategory(Map<String, dynamic> product) {
    return product['category']?.toString() ??
        product['kategori']?.toString() ??
        product['type']?.toString() ??
        product['tipe']?.toString() ??
        '';
  }

  // ==========================================================
  // CATEGORY MATCH
  // ==========================================================

  bool _isProductMatch(
    Map<String, dynamic> product,
    String requestedCategory,
  ) {
    final category = _normalize(_productCategory(product));
    final brand = _normalize(_productBrand(product));
    final name = _normalize(_productName(product));
    final sku = _normalize(_productSku(product));

    if (requestedCategory == 'transfer pulsa') {
      return category.contains('transfer pulsa') ||
          name.contains('transfer pulsa') || sku.contains('transfer');
    }

    if (requestedCategory == 'pulsa') {
      return category.contains('pulsa') ||
          category.contains('prabayar') ||
          category.contains('prepaid') ||
          name.contains('pulsa');
    }

    if (requestedCategory == 'paket data') {
      return category.contains('data') ||
          category.contains('internet') ||
          category.contains('paket data');
    }

    if (requestedCategory == 'paket sms telepon') {
      return category.contains('sms') ||
          category.contains('telepon') ||
          category.contains('telp') ||
          category.contains('voice');
    }

    if (requestedCategory == 'pln') {
      final isPln = category.contains('pln') ||
          name.contains('pln') ||
          brand == 'pln';

      final isPasca = category.contains('pascabayar') ||
          category.contains('pasca bayar') ||
          name.contains('pascabayar') ||
          name.contains('pasca bayar');

      return isPln && !isPasca;
    }

    if (requestedCategory == 'pln pascabayar') {
      return category.contains('pascabayar') ||
          category.contains('pasca bayar');
    }

    if (requestedCategory == 'telkom') {
      final isTelkom = category.contains('telkom') ||
          category.contains('indihome') ||
          category.contains('internet rumah') ||
          category.contains('wifi') ||
          category.contains('telepon rumah') ||
          brand == 'telkom' ||
          brand == 'indihome';

      final isTelkomsel = brand.contains('telkomsel') ||
          category.contains('telkomsel') ||
          name.contains('telkomsel') ||
          sku.contains('tsel');

      return isTelkom && !isTelkomsel;
    }

    if (requestedCategory == 'e money') {
      return category.contains('e money') ||
          category.contains('ewallet') ||
          category.contains('e wallet') ||
          category.contains('dompet digital') ||
          category.contains('wallet');
    }

    if (requestedCategory == 'games') {
      return category.contains('game') ||
          category.contains('games');
    }

    if (requestedCategory == 'voucher game') {
      return category.contains('voucher game') ||
          (category.contains('game') &&
              category.contains('voucher'));
    }

    if (requestedCategory == 'top up game') {
      return category.contains('top up game') ||
          category.contains('topup game') ||
          (category.contains('game') &&
              category.contains('topup'));
    }

    if (requestedCategory == 'pdam') {
      return category.contains('pdam') ||
          category.contains('air');
    }

    if (requestedCategory == 'bpjs kesehatan') {
      return category.contains('bpjs') ||
          category.contains('kesehatan');
    }

    if (requestedCategory == 'angsuran kredit') {
      return category.contains('angsuran') ||
          category.contains('kredit') ||
          category.contains('cicilan');
    }

    if (requestedCategory == 'hp pascabayar') {
      return category.contains('pascabayar') &&
          (category.contains('hp') ||
              category.contains('handphone') ||
              category.contains('seluler'));
    }

    if (requestedCategory == 'tv berlangganan') {
      return category.contains('tv') ||
          category.contains('televisi') ||
          category.contains('kabel');
    }

    if (requestedCategory == 'pbb') {
      return category.contains('pbb') ||
          category.contains('pajak bumi');
    }

    if (requestedCategory == 'pgn') {
      return category.contains('pgn') ||
          brand == 'pgn' ||
          name.contains('pgn');
    }

    if (requestedCategory == 'e samsat') {
      return category.contains('samsat') ||
          category.contains('e samsat');
    }

    if (requestedCategory == 'tiket perjalanan') {
      return category.contains('tiket') ||
          category.contains('travel') ||
          category.contains('perjalanan');
    }

    if (requestedCategory == 'streaming') {
      return category.contains('streaming') ||
          category.contains('digital');
    }

    if (requestedCategory == 'masa aktif') {
      return category.contains('masa aktif') ||
          category.contains('aktif');
    }

    if (requestedCategory == 'aktivasi voucher') {
      return category.contains('aktivasi') ||
          category.contains('voucher');
    }

    if (requestedCategory == 'paket perdana') {
      return category.contains('perdana') ||
          category.contains('starter');
    }

    if (requestedCategory == 'voucher digital') {
      return category.contains('voucher') ||
          category.contains('digital');
    }

    return category.contains(requestedCategory) ||
        brand.contains(requestedCategory);
  }

  bool _matchesBrandFilter(Map<String, dynamic> product) {
    final requested = _normalize(widget.brandFilter);
    if (requested.isEmpty) return true;
    final brand = _normalize(_productBrand(product));
    final name = _normalize(_productName(product));
    if (requested.contains('telkomsel') || requested == 'tsel') {
      return brand.contains('telkomsel') || brand == 'tsel' || name.contains('telkomsel');
    }
    if (requested == 'tri' || requested == '3') {
      return brand == 'tri' || brand == 'three' || brand == '3' || name.contains('tri');
    }
    if (requested.contains('indosat')) return brand.contains('indosat') || brand == 'im3' || name.contains('indosat');
    if (requested.contains('smart')) return brand.contains('smart') || name.contains('smartfren');
    if (requested.contains('by u') || requested == 'byu') return brand.replaceAll(' ', '') == 'byu' || name.contains('byu');
    if (requested == 'xl') return brand == 'xl' || brand.contains('xl axiata') || name.contains(' xl ');
    if (requested == 'axis') return brand.contains('axis') || name.contains('axis');
    if (requested.contains('gojek') || requested.contains('gopay') || requested.contains('go pay')) {
      return brand.contains('gopay') || brand.contains('go pay') || brand.contains('gojek') || name.contains('gopay');
    }
    if (requested.contains('grab')) return brand.contains('grab') || name.contains('grab');
    if (requested.contains('indrive')) return brand.contains('indrive') || name.contains('indrive');
    if (requested.contains('maxim')) return brand.contains('maxim') || name.contains('maxim');
    if (requested.contains('shopee')) return brand.contains('shopee') || name.contains('shopee');
    if (requested.contains('dana')) return brand.contains('dana') || name.contains('dana');
    if (requested.contains('link')) return brand.contains('linkaja') || name.contains('linkaja');
    if (requested == 'ovo') return brand == 'ovo' || name.contains('ovo');
    return brand.contains(requested) || name.contains(requested);
  }

  // ==========================================================
  // RESOLVE CATEGORY
  // ==========================================================

  String _resolveRequestedCategory() {
    final kategori = _normalize(widget.kategori);

    if (kategori.contains('pln pasca')) {
      return 'pln pascabayar';
    }

    if (kategori.contains('telkom') ||
        kategori.contains('indihome') ||
        kategori.contains('wifi')) {
      return 'telkom';
    }

    if (kategori.contains('pulsa')) {
      return 'pulsa';
    }

    if (kategori.contains('paket data')) {
      return 'paket data';
    }

    if (kategori.contains('sms') ||
        kategori.contains('telepon') ||
        kategori.contains('telp')) {
      return 'paket sms telepon';
    }

    if (kategori.contains('token') &&
        kategori.contains('pln')) {
      return 'pln';
    }

    if (kategori.contains('top up game') ||
        kategori.contains('topup game')) {
      return 'top up game';
    }

    if (kategori.contains('voucher game')) {
      return 'voucher game';
    }

    if (kategori.contains('game')) {
      return 'games';
    }

    if (kategori.contains('e-wallet') ||
        kategori.contains('ewallet') ||
        kategori.contains('e wallet')) {
      return 'e money';
    }

    if (kategori.contains('pdam')) {
      return 'pdam';
    }

    if (kategori.contains('bpjs')) {
      return 'bpjs kesehatan';
    }

    if (kategori.contains('angsuran')) {
      return 'angsuran kredit';
    }

    if (kategori.contains('hp pasca')) {
      return 'hp pascabayar';
    }

    if (kategori.contains('tv')) {
      return 'tv berlangganan';
    }

    if (kategori.contains('pbb')) {
      return 'pbb';
    }

    if (kategori.contains('pgn')) {
      return 'pgn';
    }

    if (kategori.contains('samsat')) {
      return 'e samsat';
    }

    if (kategori.contains('tiket')) {
      return 'tiket perjalanan';
    }

    if (kategori.contains('streaming')) {
      return 'streaming';
    }

    if (kategori.contains('masa aktif')) {
      return 'masa aktif';
    }

    if (kategori.contains('aktivasi voucher')) {
      return 'aktivasi voucher';
    }

    if (kategori.contains('perdana')) {
      return 'paket perdana';
    }

    if (kategori.contains('voucher digital')) {
      return 'voucher digital';
    }

    return kategori;
  }

  // ==========================================================
  // LOAD PRODUCT
  // ==========================================================

  Future<void> _fetchProdukDariFirestore() async {
    if (!mounted) return;

    setState(() {
      _isLoadingData = true;
      _hasLoadError = false;
    });

    try {
      var allProducts = widget.productLoader != null
          ? await widget.productLoader!()
          : await FirestoreService.ambilProdukAktif();
      if (widget.productLoader == null) {
        allProducts = await FirestoreService.terapkanHargaKatalog(
          allProducts,
          await FirestoreService.ambilLevelMember(),
        );
      }

      final requestedCategory =
          _resolveRequestedCategory();

      final filteredProducts = allProducts
          .where((product) =>
              _isProductMatch(product, requestedCategory) &&
              _matchesBrandFilter(product))
          .toList();

      filteredProducts.sort((a, b) {
        final orderA = _parseDouble(a['displayOrder']).toInt();
        final orderB = _parseDouble(b['displayOrder']).toInt();
        if (orderA != orderB) return orderA.compareTo(orderB);
        return _hargaJual(a).compareTo(_hargaJual(b));
      });

      final brandSet = <String>{};

      for (final product in filteredProducts) {
        final brand = _productBrand(product).trim();

        if (brand.isNotEmpty) {
          brandSet.add(brand);
        }
      }

      final brands = <String>[
        'Semua',
        ...brandSet.toList()
          ..sort(
            (a, b) => a.toLowerCase().compareTo(
              b.toLowerCase(),
            ),
          ),
      ];

      if (!mounted) return;

      setState(() {
        _produkList = filteredProducts;
        _filteredProducts = filteredProducts;
        _brands = brands;
        _selectedBrand = 'Semua';
        _isLoadingData = false;

        if (_selectedSku != null &&
            !_produkList.any(
              (p) => _productSku(p) == _selectedSku,
            )) {
          _selectedSku = null;
          _selectedProductData = null;
        }
      });

      _filterProduk();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoadingData = false;
        _hasLoadError = true;
      });
    }
  }

  // ==========================================================
  // FILTER
  // ==========================================================

  void _filterProduk() {
    final query = _normalize(
      _searchController.text,
    );

    final brand = _normalize(
      _selectedBrand,
    );

    final result = _produkList.where(
      (product) {
        final nama = _normalize(
          _productName(product),
        );

        final sku = _normalize(
          _productSku(product),
        );

        final productBrand = _normalize(
          _productBrand(product),
        );

        final searchMatch = query.isEmpty ||
            nama.contains(query) ||
            sku.contains(query) ||
            productBrand.contains(query);

        final brandMatch = _selectedBrand == 'Semua' ||
            productBrand == brand;

        return searchMatch && brandMatch;
      },
    ).toList();

    if (!mounted) return;

    setState(() {
      _filteredProducts = result;
    });
  }

  // ==========================================================
  // PRICE
  // ==========================================================

  double _parseDouble(dynamic value) {
    if (value == null) return 0;

    if (value is num) {
      return value.toDouble();
    }

    final text = value.toString().trim();

    if (text.isEmpty) return 0;

    final direct = double.tryParse(text);

    if (direct != null) {
      return direct;
    }

    return double.tryParse(
          text
              .replaceAll('Rp', '')
              .replaceAll('rp', '')
              .replaceAll(' ', '')
              .replaceAll('.', ''),
        ) ??
        0;
  }

  int _hargaJual(Map<String, dynamic> product) {
    final harga = product['harga_jual'] ??
        product['hargaJual'] ??
        product['selling_price'] ??
        product['sellingPrice'];

    if (harga != null) {
      final parsed = _parseDouble(harga);

      if (parsed > 0) {
        return parsed.round();
      }
    }

    final cost = _parseDouble(
      product['cost'],
    );

    final margin = _parseDouble(
      product['margin'],
    );

    return (cost + margin).round();
  }

  String _formatRupiah(num nominal) {
    return NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    ).format(nominal);
  }

  // ==========================================================
  // SELECT PRODUCT
  // ==========================================================

  void _pilihProduk(
    Map<String, dynamic> product,
  ) {
    final sku = _productSku(product);

    if (sku.isEmpty) {
      _showMessage(
        'SKU produk tidak valid.',
        danger: true,
      );
      return;
    }

    final nama = _productName(product);
    final brand = _productBrand(product);
    final harga = _hargaJual(product);

    _nomorFocus.unfocus();

    setState(() {
      _selectedSku = sku;

      _selectedProductData = {
        'sku': sku,
        'nama': nama,
        'harga': harga,
        'brand': brand,
        'category': _productCategory(product),
        'cost': _parseDouble(product['cost']),
        'margin': _parseDouble(product['margin']),
      };
    });
  }

  Future<String?> _mintaPinPembelian() async {
    final controller = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text('Verifikasi PIN Transaksi'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 6,
          decoration: const InputDecoration(labelText: 'PIN transaksi 6 digit', counterText: ''),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text('Batal')),
          ElevatedButton(
            onPressed: () {
              if (RegExp(r'^\d{6}$').hasMatch(controller.text)) {
                Navigator.pop(dialogContext, controller.text);
              }
            },
            child: Text('Verifikasi & Bayar'),
          ),
        ],
      ),
    );
    controller.dispose();
    return pin;
  }

  // ==========================================================
  // EKSEKUSI PEMBELIAN
  //
  // FLUTTER -> transaction_requests
  // BACKEND -> VALIDASI SALDO USER
  // BACKEND -> DIGIFLAZZ
  // BACKEND -> UPDATE STATUS
  // ==========================================================

  Future<void> _prosesTransaksi() async {
    final nomor = _nomorController.text.trim();

    if (nomor.isEmpty) {
      _showMessage(
        'Nomor / ID tujuan wajib diisi.',
      );
      _nomorFocus.requestFocus();
      return;
    }

    if (_selectedSku == null ||
        _selectedProductData == null) {
      _showMessage(
        'Silakan pilih produk terlebih dahulu.',
      );
      return;
    }

    if (_isProcessingTransaction) return;

    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      _showMessage(
        'Sesi login berakhir. Silakan login kembali.',
        danger: true,
      );
      return;
    }

    final harga = _parseDouble(
      _selectedProductData!['harga'],
    );

    final cost = _parseDouble(
      _selectedProductData!['cost'],
    );

    final margin = _parseDouble(
      _selectedProductData!['margin'],
    );

    if (harga <= 0) {
      _showMessage(
        'Harga produk tidak valid.',
        danger: true,
      );
      return;
    }

    setState(() {
      _isProcessingTransaction = true;
    });
    var keepPendingLock = false;

    try {
      // --------------------------------------------------------
      // CEK MAINTENANCE APLIKASI
      // --------------------------------------------------------

      final maintenance =
          await FirestoreService.ambilMaintenance();

      if (maintenance) {
        _showMessage(
          'Sistem sedang dalam pemeliharaan. Silakan coba lagi nanti.',
          danger: true,
        );
        return;
      }

      // --------------------------------------------------------
      // BUAT REQUEST TRANSAKSI
      //
      // BACKEND YANG AKAN MEMPROSES REQUEST INI.
      // API KEY DIGIFLAZZ TIDAK PERNAH MASUK KE APK.
      // --------------------------------------------------------

      final requestRef = FirebaseFirestore.instance
          .collection('transaction_requests')
          .doc();

      final requestId = requestRef.id;

      final selectedVoucher = await showVoucherPicker(context);
      if (!mounted) return;
      final pin = await _mintaPinPembelian();
      if (pin == null) {
        if (mounted) setState(() => _isProcessingTransaction = false);
        return;
      }
      final pinAuthorizationId = await TransactionRequestService.authorizePurchase(
        pin: pin,
        requestId: requestId,
        sku: _selectedSku!,
        customerNo: nomor,
      );

      await requestRef.set({
        'requestId': requestId,

        // USER
        'uid': user.uid,
        'pinAuthorizationId': pinAuthorizationId,
        if (selectedVoucher != null) 'voucherCode': selectedVoucher['voucherCode'],
        if (selectedVoucher != null) 'voucherClaimId': selectedVoucher['voucherClaimId'],

        // PRODUK
        'sku': _selectedSku,
        'buyer_sku_code': _selectedSku,
        'productName':
            _selectedProductData!['nama']?.toString() ?? '-',
        'category':
            _selectedProductData!['category']?.toString() ??
                widget.kategori,
        'brand':
            _selectedProductData!['brand']?.toString() ?? '',

        // TUJUAN
        'customerNo': nomor,
        'customer_no': nomor,

        // HARGA
        'amount': harga.round(),
        'expectedPrice': harga.round(),
        'sellingPrice': harga.round(),
        'cost': cost.round(),
        'margin': margin.round(),

        // STATUS
        'status': 'WAITING',
        'isTest': false,
        'testMode': false,
        'digiflazzSent': false,

        // SUMBER
        'source': 'PPOB_GENERIC',
        'categoryScreen': widget.kategori,

        // WAKTU
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      _showMessage(
        'Permintaan transaksi dikirim. Memproses...',
      );

      // --------------------------------------------------------
      // TUNGGU BACKEND MENGUBAH STATUS
      // --------------------------------------------------------

      final completer =
          Completer<Map<String, dynamic>>();

      await _transactionSubscription?.cancel();

      _transactionSubscription = requestRef
          .snapshots()
          .listen(
        (snapshot) {
          if (!snapshot.exists) return;

          final data = snapshot.data();

          if (data == null) return;

          final status =
              data['status']?.toString().toUpperCase() ?? '';

          // ----------------------------------------------------
          // BERHASIL
          // ----------------------------------------------------

          if (status == 'SUCCESS' ||
              status == 'SUKSES' ||
              status == 'BERHASIL') {
            if (!completer.isCompleted) {
              completer.complete(data);
            }
            return;
          }

          // ----------------------------------------------------
          // GAGAL
          // ----------------------------------------------------

          if (status == 'FAILED' ||
              status == 'FAIL' ||
              status == 'GAGAL' ||
              status == 'ERROR' ||
              status == 'CANCELLED' ||
              status == 'CANCELED') {
            if (!completer.isCompleted) {
              completer.complete(data);
            }
          }
        },
        onError: (error) {
          if (!completer.isCompleted) {
            completer.completeError(error);
          }
        },
      );

      // --------------------------------------------------------
      // BATAS TUNGGU
      // --------------------------------------------------------

      final result = await completer.future.timeout(
        const Duration(seconds: 90),
        onTimeout: () {
          keepPendingLock = true;
          return {
            'status': 'TIMEOUT',
            'message':
                'Transaksi masih diproses. Silakan cek riwayat transaksi.',
          };
        },
      );

      if (!mounted) return;

      final status =
          result['status']?.toString().toUpperCase() ?? '';

      final rc = result['providerRc']?.toString() ?? result['rc']?.toString() ?? '';
      final message = rc == 'PRICE_CHANGED'
          ? 'Harga berubah, muat ulang'
          : result['providerMessage']?.toString() ??
              result['failureReason']?.toString() ??
              result['message']?.toString() ??
              result['msg']?.toString() ??
              '';

      // --------------------------------------------------------
      // SUCCESS
      // --------------------------------------------------------

      if (status == 'SUCCESS' ||
          status == 'SUKSES' ||
          status == 'BERHASIL') {
        _showTransactionSuccess(
          productName:
              _selectedProductData!['nama']?.toString() ?? '-',
          nomor: nomor,
          harga: harga,
          message: message,
        );

        return;
      }

      // --------------------------------------------------------
      // FAILED
      // --------------------------------------------------------

      if (status == 'FAILED' ||
          status == 'FAIL' ||
          status == 'GAGAL' ||
          status == 'ERROR' ||
          status == 'CANCELLED' ||
          status == 'CANCELED') {
        _showMessage(
          rc == 'PRICE_CHANGED'
              ? 'Harga berubah, muat ulang'
              : (message.isEmpty ? 'Transaksi gagal diproses.' : message),
          danger: true,
        );
        if (rc == 'PRICE_CHANGED') {
          _selectedSku = null;
          _selectedProductData = null;
          await _fetchProdukDariFirestore();
        }

        return;
      }

      // --------------------------------------------------------
      // TIMEOUT / MASIH DIPROSES
      // --------------------------------------------------------

      _showMessage(
        'Transaksi masih diproses. Silakan cek riwayat transaksi.',
      );
    } catch (e) {
      if (!mounted) return;

      _showMessage(
        'Gagal membuat transaksi. Silakan coba lagi.',
        danger: true,
      );
    } finally {
      if (!mounted) return;

      if (!keepPendingLock) {
        setState(() {
          _isProcessingTransaction = false;
        });
      }
    }
  }

  // ==========================================================
  // SUCCESS DIALOG
  // ==========================================================

  void _showTransactionSuccess({
    required String productName,
    required String nomor,
    required double harga,
    required String message,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_circle_rounded,
                  color: Colors.green,
                  size: 27,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Transaksi Berhasil',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              _detailTransaksi(
                'Produk',
                productName,
              ),
              const SizedBox(height: 8),
              _detailTransaksi(
                'Tujuan',
                nomor,
              ),
              const SizedBox(height: 8),
              _detailTransaksi(
                'Total',
                _formatRupiah(harga),
              ),
              if (message.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 11,
                    color: _tokens.textSub,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);

                setState(() {
                  _selectedSku = null;
                  _selectedProductData = null;
                });

                _nomorController.clear();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: _tokens.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'Selesai',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _detailTransaksi(
    String label,
    String value,
  ) {
    return Row(
      crossAxisAlignment:
          CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 65,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: _tokens.textSub,
            ),
          ),
        ),
        Text(': '),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: _tokens.textMain,
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // MESSAGE
  // ==========================================================

  void _showMessage(
    String message, {
    bool danger = false,
  }) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: danger
              ? _tokens.danger
              : _tokens.primary,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      );
  }

  // ==========================================================
  // CATEGORY ICON
  // ==========================================================

  IconData _categoryIcon() {
    final category = _resolveRequestedCategory();

    if (category == 'pulsa') {
      return Icons.phone_android_rounded;
    }

    if (category == 'paket data') {
      return Icons.wifi_rounded;
    }

    if (category == 'paket sms telepon') {
      return Icons.phone_in_talk_rounded;
    }

    if (category == 'pln' ||
        category == 'pln pascabayar') {
      return Icons.bolt_rounded;
    }

    if (category == 'telkom') {
      return Icons.router_rounded;
    }

    if (category == 'pdam') {
      return Icons.water_drop_rounded;
    }

    if (category == 'e money') {
      return Icons.account_balance_wallet_rounded;
    }

    if (category.contains('game')) {
      return Icons.sports_esports_rounded;
    }

    if (category == 'streaming') {
      return Icons.play_circle_fill_rounded;
    }

    if (category == 'bpjs kesehatan') {
      return Icons.health_and_safety_rounded;
    }

    if (category == 'angsuran kredit') {
      return Icons.receipt_long_rounded;
    }

    if (category == 'pbb') {
      return Icons.account_balance_rounded;
    }

    return Icons.grid_view_rounded;
  }

  // ==========================================================
  // BUILD
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _tokens.background,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: _tokens.primary,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: Text(
          widget.kategori,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh produk',
            onPressed: _isLoadingData
                ? null
                : _fetchProdukDariFirestore,
            icon: Icon(
              Icons.refresh_rounded,
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          RefreshIndicator(
            color: _tokens.primary,
            backgroundColor: Colors.white,
            onRefresh: _fetchProdukDariFirestore,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(
                20,
                18,
                20,
                150,
              ),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  _buildCategoryHeader(),
                  const SizedBox(height: 16),
                  _buildTargetField(),
                  const SizedBox(height: 18),
                  _buildPromoBanner(),
                  const SizedBox(height: 22),
                  _buildSearchField(),
                  const SizedBox(height: 14),
                  if (_brands.length > 1)
                    _buildBrandFilter(),
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 6,
                    children: [
                      Text(
                        'Pilih Produk',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: _tokens.textMain,
                        ),
                      ),
                      if (!_isLoadingData)
                        Container(
                          padding:
                              const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _tokens.primary
                                .withOpacity(0.08),
                            borderRadius:
                                BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${_filteredProducts.length} produk',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color:
                                  _tokens.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_isLoadingData)
                    _buildLoading()
                  else if (_hasLoadError)
                    _buildLoadErrorState()
                  else if (_filteredProducts.isEmpty)
                    _buildEmptyState()
                  else
                    _buildProductGrid(),
                ],
              ),
            ),
          ),
          _buildBottomPayment(),
        ],
      ),
    );
  }

  // ==========================================================
  // CATEGORY HEADER
  // ==========================================================

  Widget _buildCategoryHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            _tokens.primary,
            const Color(0xFF2563EB),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: _tokens.primary
                .withOpacity(0.18),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.18),
              borderRadius:
                  BorderRadius.circular(16),
            ),
            child: Icon(
              _categoryIcon(),
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  widget.kategori,
                  maxLines: 1,
                  overflow:
                      TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Pilih layanan favoritmu dengan harga terbaik.',
                  maxLines: 2,
                  style: TextStyle(
                    color:
                        Colors.white.withOpacity(0.82),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // TARGET
  // ==========================================================

  Widget _buildTargetField() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color:
                Colors.black.withOpacity(0.035),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: TextField(
        controller: _nomorController,
        focusNode: _nomorFocus,
        keyboardType: TextInputType.phone,
        textInputAction:
            TextInputAction.done,
        decoration: InputDecoration(
          hintText:
              'Nomor HP / ID Pelanggan / Nomor Tujuan',
          hintStyle: TextStyle(
            color: _tokens.textSub,
            fontSize: 12,
          ),
          prefixIcon: Container(
            margin: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _tokens.primary
                  .withOpacity(0.08),
              borderRadius:
                  BorderRadius.circular(11),
            ),
            child: Icon(
              Icons.person_search_rounded,
              color: _tokens.primary,
              size: 21,
            ),
          ),
          suffixIcon:
              _nomorController.text.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _nomorController.clear();
                        setState(() {});
                      },
                      icon: Icon(
                        Icons.close_rounded,
                        size: 19,
                      ),
                    )
                  : null,
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(
            vertical: 17,
            horizontal: 8,
          ),
        ),
        onChanged: (_) {
          setState(() {});
        },
      ),
    );
  }

  // ==========================================================
  // PROMO
  // ==========================================================

  Widget _buildPromoBanner() {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return Container(
      height: textScale > 1.1 ? 126 : 104,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF0F172A),
            Color(0xFF1E3A8A),
          ],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius:
            BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: _tokens.primary
                .withOpacity(0.15),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -12,
            top: -25,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    Colors.white.withOpacity(0.06),
              ),
            ),
          ),
          Positioned(
            right: 28,
            bottom: -35,
            child: Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    Colors.white.withOpacity(0.05),
              ),
            ),
          ),
          Padding(
            padding:
                const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 14,
            ),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color:
                        Colors.white.withOpacity(0.12),
                    borderRadius:
                        BorderRadius.circular(16),
                  ),
                  child: Icon(
                    Icons.local_offer_rounded,
                    color: Colors.white,
                    size: 27,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    mainAxisAlignment:
                        MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'PROMO DESAPAY',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight:
                              FontWeight.w900,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Harga bersahabat, transaksi cepat.',
                        maxLines: 1,
                        overflow:
                            TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight:
                              FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Pilih layanan • cek harga • lanjutkan',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white
                              .withOpacity(0.72),
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // SEARCH
  // ==========================================================

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      decoration: InputDecoration(
        hintText:
            'Cari produk atau nominal...',
        hintStyle: TextStyle(
          fontSize: 12,
          color: _tokens.textSub,
        ),
        prefixIcon: Icon(
          Icons.search_rounded,
          color: _tokens.primary,
        ),
        suffixIcon:
            _searchController.text.isNotEmpty
                ? IconButton(
                    onPressed: () {
                      _searchController.clear();
                    },
                    icon: Icon(
                      Icons.close_rounded,
                    ),
                  )
                : null,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius:
              BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        contentPadding:
            const EdgeInsets.symmetric(
          vertical: 15,
        ),
      ),
    );
  }

  // ==========================================================
  // BRAND
  // ==========================================================

  Widget _buildBrandFilter() {
    return SizedBox(
      height: 38,
      child: ListView.builder(
        scrollDirection:
            Axis.horizontal,
        physics:
            const BouncingScrollPhysics(),
        itemCount: _brands.length,
        itemBuilder: (context, index) {
          final brand = _brands[index];
          final selected =
              brand == _selectedBrand;

          return GestureDetector(
            onTap: () {
              setState(() {
                _selectedBrand = brand;
              });

              _filterProduk();
            },
            child: AnimatedContainer(
              duration:
                  const Duration(milliseconds: 180),
              margin:
                  const EdgeInsets.only(right: 8),
              padding:
                  const EdgeInsets.symmetric(
                horizontal: 15,
              ),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? _tokens.primary
                    : Colors.white,
                borderRadius:
                    BorderRadius.circular(20),
                border: Border.all(
                  color: selected
                      ? _tokens.primary
                      : _tokens.field,
                ),
              ),
              child: Text(
                brand,
                style: TextStyle(
                  color: selected
                      ? Colors.white
                      : _tokens.textMain,
                  fontSize: 11,
                  fontWeight:
                      FontWeight.w700,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ==========================================================
  // LOADING
  // ==========================================================

  Widget _buildLoading() {
    return Column(
      children: List.generate(
        4,
        (index) {
          return Container(
            height: 88,
            margin:
                const EdgeInsets.only(
              bottom: 12,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius:
                  BorderRadius.circular(17),
            ),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child:
                    CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color:
                      _tokens.primary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ==========================================================
  // LOAD ERROR
  // ==========================================================

  Widget _buildLoadErrorState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 40),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, color: _tokens.danger, size: 38),
          const SizedBox(height: 12),
          Text(
            'Gagal memuat produk',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: _tokens.textMain,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'Periksa koneksi internet lalu coba muat ulang katalog.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: _tokens.textSub),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: _fetchProdukDariFirestore,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Coba lagi'),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // EMPTY
  // ==========================================================

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding:
          const EdgeInsets.symmetric(
        horizontal: 25,
        vertical: 40,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius:
            BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              color: _tokens.primary
                  .withOpacity(0.07),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.inventory_2_outlined,
              color:
                  _tokens.primary,
              size: 34,
            ),
          ),
          const SizedBox(height: 15),
          Text(
            'Produk belum tersedia',
            style: TextStyle(
              fontSize: 16,
              fontWeight:
                  FontWeight.w900,
              color:
                  _tokens.textMain,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'Belum ada produk aktif untuk kategori ${widget.kategori}.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color:
                  _tokens.textSub,
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed:
                _fetchProdukDariFirestore,
            icon: Icon(
              Icons.refresh_rounded,
              size: 18,
            ),
            label: Text(
              'Muat Ulang',
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // PRODUCT GRID
  // ==========================================================

  Widget _buildProductGrid() {
    return GridView.builder(
      shrinkWrap: true,
      physics:
          const NeverScrollableScrollPhysics(),
      gridDelegate:
          SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 11,
        mainAxisSpacing: 11,
        childAspectRatio:
            MediaQuery.textScalerOf(context).scale(1) > 1.1 ? 0.72 : 1.05,
      ),
      itemCount:
          _filteredProducts.length,
      itemBuilder: (context, index) {
        final product =
            _filteredProducts[index];

        final sku =
            _productSku(product);
        final nama =
            _productName(product);
        final brand =
            _productBrand(product);
        final harga =
            _hargaJual(product);

        return _buildProductCard(
          product: product,
          sku: sku,
          nama: nama,
          brand: brand,
          harga: harga,
          isSelected:
              _selectedSku == sku,
        );
      },
    );
  }

  String? _brandLogoDomain(String brand) {
    final value = _normalize(brand);
    if (value.contains('gopay') || value.contains('go pay') || value.contains('gojek')) return 'gopay.co.id';
    if (value.contains('dana')) return 'dana.id';
    if (value.contains('shopee')) return 'shopee.co.id';
    if (value.contains('ovo')) return 'ovo.id';
    if (value.contains('linkaja') || value.contains('link aja')) return 'linkaja.id';
    if (value.contains('telkomsel') || value == 'tsel') return 'telkomsel.com';
    if (value.contains('indosat') || value == 'im3') return 'im3.id';
    if (value.contains('smartfren') || value == 'smart') return 'smartfren.com';
    if (value.contains('xl')) return 'xl.co.id';
    if (value.contains('axis')) return 'axis.co.id';
    if (value.contains('tri') || value == '3') return 'tri.co.id';
    if (value.contains('by.u') || value == 'byu') return 'byu.id';
    if (value.contains('grab')) return 'grab.com';
    if (value.contains('maxim')) return 'taximaxim.com';
    if (value.contains('indrive')) return 'indrive.com';
    return null;
  }

  // ==========================================================
  // PRODUCT CARD
  // ==========================================================

  Widget _buildProductCard({
    required Map<String, dynamic> product,
    required String sku,
    required String nama,
    required String brand,
    required int harga,
    required bool isSelected,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius:
            BorderRadius.circular(18),
        onTap: () =>
            _pilihProduk(product),
        child: AnimatedContainer(
          duration:
              const Duration(milliseconds: 180),
          padding:
              const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: isSelected
                ? _tokens.primary
                    .withOpacity(0.07)
                : Colors.white,
            borderRadius:
                BorderRadius.circular(18),
            border: Border.all(
              color: isSelected
                  ? _tokens.primary
                  : _tokens.field,
              width:
                  isSelected ? 1.8 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color:
                          _tokens.primary
                              .withOpacity(0.08),
                      blurRadius: 12,
                      offset:
                          const Offset(0, 5),
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration:
                        BoxDecoration(
                      color: isSelected
                          ? _tokens.primary
                              .withOpacity(
                                  0.12)
                          : _tokens.field,
                      borderRadius:
                          BorderRadius
                              .circular(9),
                    ),
                    child: _brandLogoDomain(brand) != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: CachedNetworkImage(
                              imageUrl: 'https://www.google.com/s2/favicons?domain=${_brandLogoDomain(brand)}&sz=128',
                              fit: BoxFit.contain,
                              placeholder: (_, __) => Icon(
                                _categoryIcon(),
                                size: 17,
                                color: _tokens.textSub,
                              ),
                              errorWidget: (_, __, ___) => Icon(
                                _categoryIcon(),
                                size: 17,
                                color: _tokens.textSub,
                              ),
                            ),
                          )
                        : Icon(
                            _categoryIcon(),
                            size: 17,
                            color: isSelected
                                ? _tokens.primary
                                : _tokens.textSub,
                          ),
                  ),
                  const Spacer(),
                  if (isSelected)
                    Icon(
                      Icons
                          .check_circle_rounded,
                      color:
                          _tokens.primary,
                      size: 19,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                nama,
                maxLines: 2,
                overflow:
                    TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight:
                      FontWeight.w900,
                  color: isSelected
                      ? _tokens.primary
                      : _tokens.textMain,
                ),
              ),
              const Spacer(),
              if (brand.isNotEmpty)
                Text(
                  brand,
                  maxLines: 1,
                  overflow:
                      TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9,
                    color:
                        _tokens.textSub,
                    fontWeight:
                        FontWeight.w600,
                  ),
                ),
              if ((product['priceLabel'] ?? '').toString().isNotEmpty)
                Text(
                  product['priceLabel'].toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9, color: _tokens.primary, fontWeight: FontWeight.w800),
                ),
              if ((product['promoPrice'] as num?) != null && (product['promoPrice'] as num) > harga)
                Text(
                  _formatRupiah((product['promoPrice'] as num).toInt()),
                  style: const TextStyle(fontSize: 9, color: Colors.grey, decoration: TextDecoration.lineThrough),
                ),
              const SizedBox(height: 3),
              Text(
                _formatRupiah(harga),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight:
                      FontWeight.w900,
                  color: isSelected
                      ? _tokens.primary
                      : _tokens.textMain,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================================
  // BOTTOM PAYMENT
  // ==========================================================

  Widget _buildBottomPayment() {
    final selected =
        _selectedProductData;

    final harga = selected == null
        ? 0
        : _parseDouble(
            selected['harga'],
          );

    return Align(
      alignment:
          Alignment.bottomCenter,
      child: SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          padding:
              const EdgeInsets.fromLTRB(
            16,
            12,
            16,
            12,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius:
                const BorderRadius.vertical(
              top: Radius.circular(22),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black
                    .withOpacity(0.08),
                blurRadius: 20,
                offset:
                    const Offset(0, -7),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment
                          .start,
                  mainAxisSize:
                      MainAxisSize.min,
                  children: [
                    Text(
                      'Total Pembayaran',
                      style: TextStyle(
                        fontSize: 10,
                        color:
                            _tokens.textSub,
                        fontWeight:
                            FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatRupiah(harga),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(
                        fontSize: 17,
                        color:
                            _tokens.primary,
                        fontWeight:
                            FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed:
                      _selectedSku == null ||
                              _isProcessingTransaction
                          ? null
                          : _prosesTransaksi,
                  style:
                      ElevatedButton.styleFrom(
                    backgroundColor:
                        _tokens.primary,
                    disabledBackgroundColor:
                        Colors.grey.shade300,
                    foregroundColor:
                        Colors.white,
                    disabledForegroundColor:
                        Colors.grey.shade500,
                    elevation: 0,
                    minimumSize: const Size(108, 48),
                    padding:
                        const EdgeInsets
                            .symmetric(
                      horizontal: 14,
                    ),
                    shape:
                        RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius
                              .circular(15),
                    ),
                  ),
                  child:
                      _isProcessingTransaction
                          ? const SizedBox(
                              width: 21,
                              height: 21,
                              child:
                                  CircularProgressIndicator(
                                strokeWidth: 2,
                                color:
                                    Colors.white,
                              ),
                            )
                          : Row(
                              mainAxisSize:
                                  MainAxisSize
                                      .min,
                              children: [
                                Text(
                                  'Lanjutkan',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      TextStyle(
                                    fontWeight:
                                        FontWeight
                                            .w800,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(
                                  width: 7,
                                ),
                                Icon(
                                  Icons
                                      .arrow_forward_rounded,
                                  size: 18,
                                ),
                              ],
                            ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================================
  // DISPOSE
  // ==========================================================

  @override
  void dispose() {
    _transactionSubscription?.cancel();

    _nomorController.dispose();
    _searchController.dispose();
    _nomorFocus.dispose();

    super.dispose();
  }
}
