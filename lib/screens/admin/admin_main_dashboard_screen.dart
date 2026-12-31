import 'dart:math';
import 'package:flutter/material.dart';
import '../../services/withdrawal_service.dart';
import '../../core/errors/user_facing_error.dart';
import '../../services/app_notification_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../services/firestore_service.dart';
import '../../services/pricing_backend_service.dart';
import '../../services/digiflazz_service.dart';
import '../../services/supabase_business_functions.dart';
import '../belanjaku/admin/admin_belanjaku_dashboard_screen.dart' as belanjaku_admin;
import 'courier_management_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  final int initialMenu;
  final bool embedded;

  const AdminDashboardScreen({
    super.key,
    this.initialMenu = 0,
    this.embedded = false,
  });

  @override
  State<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState
    extends State<AdminDashboardScreen> {
  int menu = 0;

  bool maintenance = false;
  bool loading = false;

  double saldoDigiflazz = 0.0;

  List<Map<String, dynamic>> products = [];
  List<Map<String, dynamic>> transactions = [];
  List<Map<String, dynamic>> users = [];
  List<Map<String, dynamic>> kyc = [];
  List<Map<String, dynamic>> devices = [];
  List<Map<String, dynamic>> mutations = [];
  List<Map<String, dynamic>> announcements = [];
  Future<List<Map<String, dynamic>>>? _withdrawalsFuture;

  String _newWalletIdempotencyKey() {
    final random = Random.secure();
    return List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
  }

  @override
  void initState() {
    super.initState();
    menu = widget.initialMenu;
    _loadCurrentMenu();
  }

  Future<void> _loadCurrentMenu() async {
    if (mounted) setState(() => loading = true);
    try {
      switch (menu) {
        case 0:
          await Future.wait([loadSettings(), loadProducts(), loadTransactions(), loadUsers(), loadKyc(), loadSaldo()]);
          break;
        case 1:
          await loadProducts();
          break;
        case 2:
          await loadTransactions();
          break;
        case 3:
          await loadUsers();
          break;
        case 4:
          await loadKyc();
          break;
        case 5:
          await loadDevices();
          break;
        case 6:
          await loadMutations();
          break;
        case 7:
          await loadAnnouncements();
          break;
        case 8:
          _withdrawalsFuture = WithdrawalService().getAdminWithdrawals();
          break;
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  // =========================================================
  // LOAD DATA
  // =========================================================

  Future<void> loadSettings() async {
    try {
      maintenance =
          await FirestoreService.ambilMaintenance();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> loadProducts() async {
    try {
      products =
          await FirestoreService.ambilSemuaProduk();

      // Produk TEST tidak ditampilkan di dashboard produksi.
      products = products
          .where((p) => p['isTest'] != true)
          .toList();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> loadTransactions() async {
    try {
      transactions =
          await FirestoreService.ambilSemuaTransaksi();

      // Transaksi TEST tidak ditampilkan di dashboard produksi.
      transactions = transactions
          .where((trx) => trx['isTest'] != true)
          .toList();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> loadUsers() async {
    try {
      users = await FirestoreService.ambilUsers();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> loadKyc() async {
    try {
      kyc =
          await FirestoreService.ambilKycPending();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> loadDevices() async {
    try {
      devices =
          await FirestoreService.ambilDevices();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> loadMutations() async {
    try {
      mutations =
          await FirestoreService.ambilMutasiBank();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> loadAnnouncements() async {
    try {
      announcements =
          await FirestoreService.ambilPengumuman();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> loadSaldo() async {
    try {
      final saldo =
          await DigiflazzService().cekSaldoModal();

      saldoDigiflazz =
          (saldo as num).toDouble();
    } catch (_) {}

    if (mounted) {
      setState(() {});
    }
  }

  // =========================================================
  // FORMAT RUPIAH
  // =========================================================

  String rp(num value) {
    return 'Rp ${value.toStringAsFixed(0).replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        )}';
  }

  // =========================================================
  // DASHBOARD
  // =========================================================

  Widget dashboard() {
    final sukses = transactions
        .where((x) => x['status'] == 'SUCCESS')
        .length;

    final gagal = transactions
        .where((x) => x['status'] == 'FAILED')
        .length;

    double profit = 0.0;

    for (final trx in transactions) {
      if (trx['status'] == 'SUCCESS') {
        final margin = trx['margin'] is num
            ? (trx['margin'] as num).toDouble()
            : 0.0;

        final fee = trx['fee'] is num
            ? (trx['fee'] as num).toDouble()
            : 0.0;

        profit += margin - fee;
      }
    }

    return RefreshIndicator(
      onRefresh: _loadCurrentMenu,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'DesaPay Command Center',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (loading)
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                ),
            ],
          ),

          const SizedBox(height: 20),

          SwitchListTile(
            title: const Text(
              'Mode Pemeliharaan',
              style: TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),
            subtitle: Text(
              maintenance
                  ? 'APK user sedang maintenance'
                  : 'Sistem normal',
            ),
            value: maintenance,
            onChanged: (value) async {
              try {
                await FirestoreService
                    .setMaintenance(value);

                if (!mounted) return;

                setState(() {
                  maintenance = value;
                });
              } catch (e) {
                _msg(
                  'Gagal mengubah maintenance: $e',
                );
              }
            },
          ),

          const SizedBox(height: 15),

          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _card(
                'Saldo Digiflazz',
                rp(saldoDigiflazz),
                Icons.account_balance_wallet,
              ),
              _card(
                'Produk',
                '${products.length}',
                Icons.inventory,
              ),
              _card(
                'Transaksi',
                '${transactions.length}',
                Icons.receipt_long,
              ),
              _card(
                'Berhasil',
                '$sukses',
                Icons.check_circle,
              ),
              _card(
                'Gagal',
                '$gagal',
                Icons.error,
              ),
              _card(
                'Pengguna',
                '${users.length}',
                Icons.people,
              ),
              _card(
                'KYC Pending',
                '${kyc.length}',
                Icons.verified_user,
              ),
              _card(
                'Profit Netto',
                rp(profit),
                Icons.trending_up,
              ),
            ],
          ),

          const SizedBox(height: 25),

          _failedWarning(),

          const SizedBox(height: 20),

          const Text(
            'Keuntungan Netto Hari Ini',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 10),

          Card(
            child: ListTile(
              leading: const Icon(Icons.show_chart),
              title: Text(
                rp(profit),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                'Dihitung dari margin - biaya transaksi\n'
                'Update: ${DateTime.now()}',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(
    String title,
    String value,
    IconData icon,
  ) {
    return SizedBox(
      width: 220,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Icon(icon, size: 35),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(title),
                    const SizedBox(height: 5),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _failedWarning() {
    int count = 0;

    for (final trx in transactions.take(10)) {
      if (trx['status'] == 'FAILED') {
        count++;
      } else {
        break;
      }
    }

    if (count < 3) {
      return const SizedBox();
    }

    return Card(
      color: Colors.red.shade50,
      child: ListTile(
        leading: const Icon(
          Icons.warning,
          color: Colors.red,
        ),
        title: const Text(
          'PERINGATAN TRANSAKSI',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          '$count transaksi gagal beruntun terdeteksi.',
        ),
      ),
    );
  }

  // =========================================================
  // PRODUK PPOB
  // =========================================================

  Widget productsPage() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Manajemen Produk PPOB',
                  style: TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                onPressed: loadProducts,
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh Produk',
              ),
            ],
          ),
        ),

        const Divider(height: 1),

        Expanded(
          child: products.isEmpty
              ? const Center(
                  child: Text(
                    'Produk PPOB belum tersedia.',
                  ),
                )
              : SingleChildScrollView(
                  scrollDirection:
                      Axis.horizontal,
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(
                          label: Text('SKU'),
                        ),
                        DataColumn(
                          label: Text('Produk'),
                        ),
                        DataColumn(
                          label: Text('Kategori'),
                        ),
                        DataColumn(
                          label: Text('Modal'),
                        ),
                        DataColumn(
                          label: Text('Margin'),
                        ),
                        DataColumn(
                          label: Text('Harga Jual'),
                        ),
                        DataColumn(
                          label: Text('Aktif'),
                        ),
                      ],
                      rows: products.map((p) {
                        final cost = p['cost'] is num
                            ? p['cost'] as num
                            : 0;

                        final margin =
                            p['margin'] is num
                                ? p['margin'] as num
                                : 0;

                        final jual = p['sellingPrice'] is num
                            ? p['sellingPrice'] as num
                            : cost + margin;

                        return DataRow(
                          cells: [
                            DataCell(
                              Text(
                                '${p['sku'] ?? '-'}',
                              ),
                            ),
                            DataCell(
                              SizedBox(
                                width: 220,
                                child: Text(
                                  '${p['name'] ?? '-'}',
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                '${p['category'] ?? '-'}',
                              ),
                            ),
                            DataCell(
                              Text(rp(cost)),
                            ),
                            DataCell(
                              Text(
                                rp(margin),
                                style: const TextStyle(color: Colors.grey),
                              ),
                            ),
                            DataCell(
                              Text(
                                rp(jual),
                                style:
                                    const TextStyle(
                                  fontWeight:
                                      FontWeight.bold,
                                ),
                              ),
                            ),
                            DataCell(
                              Switch(
                                value:
                                    p['active'] == true,
                                onChanged:
                                    (value) async {
                                  final sku =
                                      p['sku']
                                              ?.toString() ??
                                          '';

                                  if (sku.isEmpty) {
                                    return;
                                  }

                                  try {
                                    await PricingBackendService.invokeLegacyName(
                                      'adminSetProductActive',
                                      {
                                        'sku': sku,
                                        'active': value,
                                      },
                                    );

                                    await loadProducts();
                                  } catch (e) {
                                    _msg(
                                      'Gagal mengubah status produk: $e',
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  // =========================================================
  // USER + SALDO
  // =========================================================

  Widget usersPage() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Manajemen Pengguna & Saldo',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 15),

        if (!widget.embedded) ...[
          ElevatedButton.icon(
            onPressed: _setLimitUnverified,
            icon: const Icon(Icons.lock),
            label: const Text('Atur Limit Saldo User Belum KYC'),
          ),
          const SizedBox(height: 15),
        ],

        ...users.map(
          (user) => Card(
            child: ListTile(
              title: Text(
                '${user['name'] ?? user['email'] ?? user['id']}',
              ),
              subtitle: Text(
                'Saldo: ${rp(user['balance'] ?? 0)}\n'
                'KYC: ${user['kycStatus'] ?? 'BELUM'}',
              ),
              trailing: Wrap(
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.add,
                    ),
                    tooltip: 'Tambah Saldo',
                    onPressed: () =>
                        _ubahSaldo(user, true),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.remove,
                    ),
                    tooltip: 'Kurangi Saldo',
                    onPressed: () =>
                        _ubahSaldo(user, false),
                  ),
                  if (!widget.embedded)
                    IconButton(
                      icon: const Icon(Icons.tune),
                      tooltip: 'Atur Limit',
                      onPressed: () => _setLimitUser(user),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // =========================================================
  // ADMIN ADJUST BALANCE
  // =========================================================
  //
  // PENTING:
  // Fungsi ini TIDAK mengubah Firestore users secara langsung.
  //
  // Flutter -> Supabase Edge Function admin-wallet-operations.
  // Backend memverifikasi role/TOTP, alasan, nominal, dan menjalankan
  // perubahan saldo + ledger secara atomik dengan idempotency key acak.
  // - cek login
  // - cek role admin
  // - validasi UID
  // - validasi alasan
  // - validasi nominal
  // - transaksi atomik
  // - update saldo
  // - membuat balance_ledger
  //
  // Tidak ada penulisan saldo langsung dari klien.
  //
  // =========================================================

  Future<void> _ubahSaldo(
    Map<String, dynamic> user,
    bool tambah,
  ) async {
    final uid =
        user['id']?.toString().trim() ?? '';

    if (uid.isEmpty) {
      _msg(
        'UID user tidak ditemukan.',
      );
      return;
    }

    final nominalController =
        TextEditingController();

    final alasanController =
        TextEditingController();

    bool submitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (
            context,
            setDialogState,
          ) {
            return AlertDialog(
              title: Text(
                tambah
                    ? 'Tambah Saldo'
                    : 'Kurangi Saldo',
              ),

              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize:
                      MainAxisSize.min,
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      'User: ${user['name'] ?? user['email'] ?? uid}',
                      style: const TextStyle(
                        fontWeight:
                            FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      'UID: $uid',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      'Saldo sekarang: ${rp(user['balance'] ?? 0)}',
                    ),

                    const SizedBox(height: 20),

                    TextField(
                      controller:
                          nominalController,
                      enabled: !submitting,
                      keyboardType:
                          TextInputType.number,
                      autofocus: true,
                      decoration:
                          const InputDecoration(
                        labelText:
                            'Nominal',
                        hintText:
                            'Contoh: 10000',
                        prefixText:
                            'Rp ',
                        border:
                            OutlineInputBorder(),
                      ),
                    ),

                    const SizedBox(height: 15),

                    TextField(
                      controller:
                          alasanController,
                      enabled: !submitting,
                      maxLines: 3,
                      decoration:
                          const InputDecoration(
                        labelText:
                            'Alasan perubahan',
                        hintText:
                            'Contoh: Koreksi saldo manual',
                        border:
                            OutlineInputBorder(),
                      ),
                    ),

                    const SizedBox(height: 12),

                    Container(
                      width: double.infinity,
                      padding:
                          const EdgeInsets.all(
                        10,
                      ),
                      decoration:
                          BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(
                          8,
                        ),
                        color: tambah
                            ? Colors.green
                                .withValues(
                                alpha: 0.08,
                              )
                            : Colors.red
                                .withValues(
                                alpha: 0.08,
                              ),
                      ),
                      child: Text(
                        tambah
                            ? 'Saldo user akan BERTAMBAH.'
                            : 'Saldo user akan BERKURANG.',
                        style: TextStyle(
                          fontWeight:
                              FontWeight.bold,
                          color: tambah
                              ? Colors.green
                              : Colors.red,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () {
                          Navigator.pop(
                            dialogContext,
                          );
                        },
                  child:
                      const Text('Batal'),
                ),

                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          final nominalText =
                              nominalController
                                  .text
                                  .trim();

                          final alasan =
                              alasanController
                                  .text
                                  .trim();

                          if (nominalText
                              .isEmpty) {
                            _msg(
                              'Nominal wajib diisi.',
                            );
                            return;
                          }

                          final nominal =
                              int.tryParse(
                            nominalText,
                          );

                          if (nominal == null ||
                              nominal <= 0) {
                            _msg(
                              'Nominal harus berupa angka lebih dari 0.',
                            );
                            return;
                          }

                          if (nominal >
                              100000000) {
                            _msg(
                              'Maksimal perubahan saldo adalah Rp 100.000.000.',
                            );
                            return;
                          }

                          if (alasan.isEmpty) {
                            _msg(
                              'Alasan perubahan saldo wajib diisi.',
                            );
                            return;
                          }

                          if (alasan.length >
                              500) {
                            _msg(
                              'Alasan terlalu panjang.',
                            );
                            return;
                          }

                          final amount =
                              tambah
                                  ? nominal
                                  : -nominal;

                          setDialogState(() {
                            submitting =
                                true;
                          });

                          try {
                            // =================================================
                            // PANGGIL CLOUD FUNCTION adminAdjustBalance
                            // =================================================

                            final key = _newWalletIdempotencyKey();
                            final resultData =
                                await SupabaseBusinessFunctions.invoke(
                              'admin-wallet-operations',
                              action: 'adjust_balance',
                              data: {
                                'uid': uid,
                                'amount':
                                    amount,
                                'alasan':
                                    alasan,
                                'idempotencyKey':
                                    key,
                              },
                            );

                            if (!mounted) {
                              return;
                            }

                            Navigator.pop(
                              dialogContext,
                            );

                            await loadUsers();

                            if (!mounted) {
                              return;
                            }

                            int? before;
                            int? after;
                            String? ledgerId;

                            if (resultData
                                is Map) {
                              final rawBefore =
                                  resultData[
                                      'before'];

                              final rawAfter =
                                  resultData[
                                      'after'];

                              final rawLedger =
                                  resultData[
                                      'ledgerId'];

                              if (rawBefore
                                  is num) {
                                before =
                                    rawBefore
                                        .toInt();
                              }

                              if (rawAfter
                                  is num) {
                                after =
                                    rawAfter
                                        .toInt();
                              }

                              if (rawLedger !=
                                  null) {
                                ledgerId =
                                    rawLedger
                                        .toString();
                              }
                            }

                            final action =
                                tambah
                                    ? 'ditambahkan'
                                    : 'dikurangi';

                            String message =
                                'Saldo berhasil $action.';

                            if (before !=
                                    null &&
                                after !=
                                    null) {
                              message +=
                                  '\nSaldo: ${rp(before!)} → ${rp(after!)}';
                            }

                            if (ledgerId !=
                                null) {
                              message +=
                                  '\nLedger: $ledgerId';
                            }

                            _msg(message);
                          } on StateError catch (e) {
                            if (!mounted) {
                              return;
                            }

                            final message =
                                e.message.isNotEmpty
                                    ? e.message
                                    : 'Gagal mengubah saldo.';

                            setDialogState(() {
                              submitting =
                                  false;
                            });

                            _msg(
                              message,
                            );
                          } catch (e) {
                            if (!mounted) {
                              return;
                            }

                            setDialogState(() {
                              submitting =
                                  false;
                            });

                            _msg(
                              'Gagal mengubah saldo: $e',
                            );
                          }
                        },
                  child: submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child:
                              CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Simpan',
                        ),
                ),
              ],
            );
          },
        );
      },
    );

    nominalController.dispose();
    alasanController.dispose();
  }

  // =========================================================
  // LIMIT USER
  // =========================================================

  void _setLimitUser(
    Map<String, dynamic> user,
  ) {
    final c =
        TextEditingController();

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text(
          'Limit Saldo User',
        ),
        content: TextField(
          controller: c,
          keyboardType:
              TextInputType.number,
          decoration:
              const InputDecoration(
            labelText: 'Limit',
            prefixText: 'Rp ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(context),
            child:
                const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final limit =
                  num.tryParse(
                        c.text,
                      ) ??
                      0;

              if (limit < 0) {
                _msg(
                  'Limit tidak boleh negatif.',
                );
                return;
              }

              try {
                await FirestoreService
                    .setLimitSaldo(
                  uid: user['id'],
                  limitSaldo: limit,
                );

                if (!mounted) return;

                Navigator.pop(context);

                await loadUsers();

                _msg(
                  'Limit saldo berhasil disimpan.',
                );
              } catch (e) {
                if (!mounted) return;

                Navigator.pop(context);

                _msg(
                  'Gagal mengatur limit: $e',
                );
              }
            },
            child:
                const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  void _setLimitUnverified() {
    final c =
        TextEditingController();

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text(
          'Limit User Belum KYC',
        ),
        content: TextField(
          controller: c,
          keyboardType:
              TextInputType.number,
          decoration:
              const InputDecoration(
            labelText:
                'Limit Saldo',
            prefixText: 'Rp ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(context),
            child:
                const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final limit =
                  num.tryParse(
                        c.text,
                      ) ??
                      0;

              if (limit < 0) {
                _msg(
                  'Limit tidak boleh negatif.',
                );
                return;
              }

              try {
                await FirestoreService
                    .setLimitSaldoBelumKyc(
                  limit,
                );

                if (!mounted) return;

                Navigator.pop(context);

                _msg(
                  'Limit berhasil disimpan.',
                );
              } catch (e) {
                if (!mounted) return;

                Navigator.pop(context);

                _msg(
                  'Gagal menyimpan limit: $e',
                );
              }
            },
            child:
                const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // KYC
  // =========================================================

  Widget kycPage() {
    return ListView(
      padding:
          const EdgeInsets.all(16),
      children: [
        const Text(
          'Verifikasi KYC',
          style: TextStyle(
            fontSize: 27,
            fontWeight:
                FontWeight.bold,
          ),
        ),

        const SizedBox(height: 15),

        if (kyc.isEmpty)
          const Card(
            child: Padding(
              padding:
                  EdgeInsets.all(25),
              child: Text(
                'Tidak ada KYC menunggu persetujuan.',
              ),
            ),
          ),

        ...kyc.map(
          (user) => Card(
            child: Padding(
              padding:
                  const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment
                        .start,
                children: [
                  Text(
                    '${user['name'] ?? '-'}',
                    style:
                        const TextStyle(
                      fontSize: 18,
                      fontWeight:
                          FontWeight.bold,
                    ),
                  ),

                  Text(
                    'UID: ${user['id']}',
                  ),

                  const SizedBox(
                    height: 10,
                  ),

                  if (user['ktpUrl'] !=
                          null &&
                      user['ktpUrl']
                          .toString()
                          .isNotEmpty)
                    Image.network(
                      user['ktpUrl']
                          .toString(),
                      height: 180,
                      errorBuilder:
                          (
                        _,
                        __,
                        ___,
                      ) =>
                              const Text(
                        'Foto KTP gagal dimuat',
                      ),
                    ),

                  const SizedBox(
                    height: 10,
                  ),

                  Row(
                    children: [
                      ElevatedButton(
                        onPressed:
                            () async {
                          try {
                            await FirestoreService
                                .prosesKyc(
                              user['id'],
                              true,
                              'Disetujui Admin',
                            );

                            await loadKyc();

                            if (!mounted) {
                              return;
                            }

                            _msg(
                              'KYC berhasil disetujui.',
                            );
                          } catch (e) {
                            _msg(
                              'Gagal memproses KYC: $e',
                            );
                          }
                        },
                        child:
                            const Text(
                          'SETUJUI',
                        ),
                      ),

                      const SizedBox(
                        width: 10,
                      ),

                      OutlinedButton(
                        onPressed:
                            () async {
                          try {
                            await FirestoreService
                                .prosesKyc(
                              user['id'],
                              false,
                              'Ditolak Admin',
                            );

                            await loadKyc();

                            if (!mounted) {
                              return;
                            }

                            _msg(
                              'KYC berhasil ditolak.',
                            );
                          } catch (e) {
                            _msg(
                              'Gagal memproses KYC: $e',
                            );
                          }
                        },
                        child:
                            const Text(
                          'TOLAK',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // =========================================================
  // DEVICE
  // =========================================================

  Widget devicesPage() {
    return ListView(
      padding:
          const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Device Management',
                style: TextStyle(
                  fontSize: 27,
                  fontWeight:
                      FontWeight.bold,
                ),
              ),
            ),

            IconButton(
              onPressed:
                  loadDevices,
              icon:
                  const Icon(Icons.refresh),
            ),
          ],
        ),

        const SizedBox(height: 15),

        ...devices.map(
          (device) => Card(
            child: ListTile(
              leading:
                  const Icon(
                Icons.phone_android,
              ),
              title: Text(
                '${device['deviceName'] ?? 'Device'}',
              ),
              subtitle: Text(
                'UID: ${device['uid'] ?? '-'}\n'
                'ID: ${device['id']}',
              ),
              trailing:
                  Switch(
                value:
                    device['blocked'] !=
                        true,
                onChanged:
                    (value) async {
                  try {
                    await FirestoreService
                        .blokirDevice(
                      device['id'],
                      !value,
                    );

                    await loadDevices();
                  } catch (e) {
                    _msg(
                      'Gagal mengubah status device: $e',
                    );
                  }
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  // =========================================================
  // BANK
  // =========================================================

  Widget bankPage() {
    return ListView(
      padding:
          const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Mutasi Bank',
                style: TextStyle(
                  fontSize: 27,
                  fontWeight:
                      FontWeight.bold,
                ),
              ),
            ),

            IconButton(
              onPressed:
                  loadMutations,
              icon:
                  const Icon(Icons.refresh),
            ),
          ],
        ),

        const Text(
          'Data mutasi masuk dari sistem bank/webhook.',
        ),

        const SizedBox(height: 15),

        if (mutations.isEmpty)
          const Card(
            child: Padding(
              padding:
                  EdgeInsets.all(20),
              child: Text(
                'Belum ada mutasi bank.',
              ),
            ),
          ),

        ...mutations.map(
          (m) => Card(
            child: ListTile(
              leading:
                  const Icon(
                Icons.account_balance,
              ),
              title: Text(
                '${m['description'] ?? '-'}',
              ),
              subtitle: Text(
                'Nominal: ${rp(m['amount'] ?? 0)}\n'
                'Status: ${m['status'] ?? 'PENDING'}',
              ),
              trailing:
                  m['status'] ==
                          'PENDING'
                      ? ElevatedButton(
                          onPressed:
                              () async {
                            try {
                              await FirestoreService
                                  .tandaiMutasi(
                                m['id'],
                                'PROCESSED',
                              );

                              await loadMutations();

                              if (!mounted) {
                                return;
                              }

                              _msg(
                                'Mutasi berhasil diproses.',
                              );
                            } catch (e) {
                              _msg(
                                'Gagal memproses mutasi: $e',
                              );
                            }
                          },
                          child:
                              const Text(
                            'Proses',
                          ),
                        )
                      : const Icon(
                          Icons.check_circle,
                        ),
            ),
          ),
        ),
      ],
    );
  }

  // =========================================================
  // PENGUMUMAN
  // =========================================================

  Widget announcementPage() {
    return ListView(
      padding:
          const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Pengumuman & Promosi',
                style: TextStyle(
                  fontSize: 27,
                  fontWeight:
                      FontWeight.bold,
                ),
              ),
            ),

            ElevatedButton.icon(
              onPressed:
                  addAnnouncement,
              icon:
                  const Icon(Icons.add),
              label:
                  const Text('Tambah'),
            ),
          ],
        ),

        const SizedBox(height: 15),

        if (announcements.isEmpty)
          const Card(
            child: Padding(
              padding:
                  EdgeInsets.all(20),
              child: Text(
                'Belum ada pengumuman.',
              ),
            ),
          ),

        ...announcements.map(
          (a) => Card(
            child:
                SwitchListTile(
              title: Text(
                '${a['title'] ?? '-'}',
              ),
              subtitle: Text(
                '${a['message'] ?? '-'}',
              ),
              value:
                  a['active'] == true,
              onChanged:
                  (v) async {
                try {
                  await FirestoreService
                      .togglePengumuman(
                    a['id'],
                    v,
                  );

                  await loadAnnouncements();
                } catch (e) {
                  _msg(
                    'Gagal mengubah pengumuman: $e',
                  );
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  void addAnnouncement() {
    final title =
        TextEditingController();

    final message =
        TextEditingController();
    bool showInInbox = false;
    bool sendPush = false;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
        title:
            const Text(
          'Pengumuman Baru',
        ),
        content:
            SingleChildScrollView(
          child: Column(
            mainAxisSize:
                MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration:
                    const InputDecoration(
                  labelText:
                      'Judul',
                ),
              ),

              const SizedBox(
                height: 10,
              ),

              TextField(
                controller: message,
                decoration:
                    const InputDecoration(
                  labelText:
                      'Isi',
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tampilkan di Inbox Notifikasi'),
                value: showInInbox,
                onChanged: (value) => setDialogState(() => showInInbox = value == true),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Kirim Push FCM ke HP pengguna'),
                value: sendPush,
                onChanged: (value) => setDialogState(() => sendPush = value == true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(context),
            child:
                const Text('Batal'),
          ),

          ElevatedButton(
            onPressed: () async {
              if (title.text
                      .trim()
                      .isEmpty ||
                  message.text
                      .trim()
                      .isEmpty) {
                _msg(
                  'Judul dan isi wajib diisi.',
                );
                return;
              }

              try {
                await FirestoreService.tambahPengumuman(
                  title: title.text.trim(),
                  message: message.text.trim(),
                  active: true,
                );
                Map<String, dynamic>? delivery;
                String? pushError;
                if (showInInbox || sendPush) {
                  try {
                    delivery = await AppNotificationService.publish(
                      category: 'pengumuman',
                      title: title.text.trim(),
                      body: message.text.trim(),
                      idempotencyKey: 'announcement-${DateTime.now().microsecondsSinceEpoch}',
                      showInInbox: showInInbox,
                      sendPush: sendPush,
                    );
                  } catch (error) {
                    pushError = UserFacingError.message(
                      error,
                      fallback: 'Pengumuman tersimpan, tetapi notifikasi gagal dikirim.',
                    );
                  }
                }

                if (!mounted) return;
                Navigator.pop(context);
                await loadAnnouncements();

                final sent = delivery?['sent'] is num
                    ? (delivery!['sent'] as num).toInt()
                    : 0;
                final failed = delivery?['failed'] is num
                    ? (delivery!['failed'] as num).toInt()
                    : 0;
                // A push error does not roll back the announcement already saved.
                if (pushError != null) {
                  _msg('Pengumuman tersimpan, tetapi notifikasi gagal dipublikasikan: $pushError');
                } else if (!sendPush) {
                  _msg(showInInbox ? 'Pengumuman tersimpan dan masuk ke Inbox Promo & Info.' : 'Pengumuman tersimpan. Inbox dan push tidak diaktifkan.');
                } else if (sent == 0 && failed > 0) {
                  _msg('Pengumuman masuk inbox, tetapi push gagal ke $failed perangkat. Periksa token dan konfigurasi FCM.');
                } else if (sent == 0) {
                  _msg('Pengumuman masuk inbox. Belum ada perangkat pengguna yang terdaftar untuk menerima push.');
                } else if (failed > 0) {
                  _msg('Pengumuman tersimpan. Push terkirim ke $sent perangkat; $failed perangkat gagal.');
                } else {
                  _msg('Pengumuman terkirim ke $sent perangkat pengguna.');
                }
              } catch (error) {
                if (!mounted) return;

                Navigator.pop(context);

                _msg(
                  UserFacingError.message(
                    error,
                    fallback: 'Gagal membuat pengumuman. Silakan coba kembali.',
                  ),
                );
              }
            },
            child:
                const Text(
              'Publikasikan',
            ),
          ),
        ],
        ),
      ),
    );
  }

  // =========================================================
  // TRANSAKSI PPOB
  // =========================================================

  Widget transactionPage() {
    return ListView(
      padding:
          const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Monitor Transaksi PPOB',
                style: TextStyle(
                  fontSize: 27,
                  fontWeight:
                      FontWeight.bold,
                ),
              ),
            ),

            IconButton(
              onPressed:
                  loadTransactions,
              icon:
                  const Icon(Icons.refresh),
              tooltip:
                  'Refresh Transaksi',
            ),
          ],
        ),

        const SizedBox(height: 15),

        if (transactions.isEmpty)
          const Card(
            child: Padding(
              padding:
                  EdgeInsets.all(20),
              child: Text(
                'Belum ada transaksi PPOB.',
              ),
            ),
          ),

        ...transactions.map(
          (trx) {
            final status =
                '${trx['status'] ?? '-'}';

            final isSuccess =
                status == 'SUCCESS';

            final isPending =
                status == 'PENDING';

            return Card(
              child: ListTile(
                leading: Icon(
                  isSuccess
                      ? Icons.check_circle
                      : isPending
                          ? Icons.pending
                          : Icons.error,
                  color: isSuccess
                      ? Colors.green
                      : isPending
                          ? Colors.orange
                          : Colors.red,
                ),

                title: Text(
                  '${trx['productName'] ?? trx['product'] ?? '-'}',
                ),

                subtitle: Text(
                  'Ref: ${trx['ref_id'] ?? '-'}\n'
                  'Nominal: ${rp(trx['amount'] ?? 0)}\n'
                  'User: ${trx['uid'] ?? trx['userId'] ?? '-'}',
                ),

                trailing:
                    Text(
                  status,
                  style:
                      TextStyle(
                    fontWeight:
                        FontWeight.bold,
                    color: isSuccess
                        ? Colors.green
                        : isPending
                            ? Colors.orange
                            : Colors.red,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  // =========================================================
  // MENU
  // =========================================================

  Widget withdrawalsPage() {
    final future = _withdrawalsFuture ??= WithdrawalService().getAdminWithdrawals();
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Gagal memuat antrean penarikan dari Supabase.'),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => setState(
                    () => _withdrawalsFuture = WithdrawalService().getAdminWithdrawals(),
                  ),
                  child: const Text('Coba lagi'),
                ),
              ],
            ),
          );
        }

        final requests = snapshot.data ?? const <Map<String, dynamic>>[];
        return RefreshIndicator(
          onRefresh: () async {
            final refresh = WithdrawalService().getAdminWithdrawals();
            setState(() => _withdrawalsFuture = refresh);
            await refresh;
          },
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Permintaan Penarikan Saldo',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              if (requests.isEmpty)
                const Card(
                  child: ListTile(title: Text('Belum ada permintaan penarikan.')),
                ),
              ...requests.map((data) {
                final requestId = (data['id'] ?? '').toString();
                final status = (data['status'] ?? 'REQUESTED').toString().toUpperCase();
                final amount = (data['amount'] as num?)?.toInt() ?? 0;
                final isRequested = status == 'REQUESTED';
                final isApproved = status == 'APPROVED';
                final proofUrl = (data['transfer_proof_url'] ?? '').toString();
                final transferReference = (data['transfer_reference'] ?? '').toString();

                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rp(amount),
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text('User: ${data['user_id'] ?? '-'}'),
                        Text(
                          'Tujuan: ${data['destination_type'] ?? '-'} • '
                          '${data['destination_name'] ?? '-'}',
                        ),
                        Text('Akun: ${data['destination_account'] ?? '-'}'),
                        Text('Pemilik: ${data['destination_account_name'] ?? '-'}'),
                        Text('Status: $status'),
                        if (transferReference.isNotEmpty)
                          SelectableText('Referensi transfer: $transferReference'),
                        if (proofUrl.isNotEmpty)
                          SelectableText('Bukti transfer: $proofUrl'),
                        if ((data['review_note'] ?? '').toString().trim().isNotEmpty)
                          Text('Catatan: ${data['review_note']}'),
                        if (isRequested || isApproved) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _reviewWithdrawal(requestId, 'REJECT'),
                                icon: const Icon(Icons.close),
                                label: const Text('Tolak & kembalikan saldo'),
                              ),
                              if (isRequested)
                                FilledButton.icon(
                                  onPressed: () => _reviewWithdrawal(requestId, 'APPROVE'),
                                  icon: const Icon(Icons.check),
                                  label: const Text('Setujui'),
                                ),
                              if (isApproved)
                                FilledButton.icon(
                                  onPressed: () => _reviewWithdrawal(requestId, 'PAID'),
                                  icon: const Icon(Icons.payments_rounded),
                                  label: const Text('Selesaikan transfer'),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Future<void> _reviewWithdrawal(String requestId, String action) async {
    final reasonController = TextEditingController();
    final proofUrlController = TextEditingController();
    final referenceController = TextEditingController();
    final evidenceRequired = action == 'APPROVE' || action == 'PAID';
    String? validationMessage;

    final form = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(
            action == 'REJECT'
                ? 'Tolak penarikan?'
                : action == 'PAID'
                    ? 'Selesaikan penarikan?'
                    : 'Setujui penarikan?',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  action == 'REJECT'
                      ? 'Saldo yang sudah direservasi akan dilepas dan dikembalikan ke saldo tersedia.'
                      : action == 'PAID'
                          ? 'Konfirmasi transfer yang sudah dilakukan. Saldo akan didebit dan reservasi dilepas.'
                          : 'Setelah disetujui, reservasi tetap ditahan sampai transfer diselesaikan.',
                ),
                if (evidenceRequired) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: proofUrlController,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'URL bukti transfer',
                      hintText: 'https://...',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: referenceController,
                    decoration: const InputDecoration(
                      labelText: 'Nomor referensi transfer',
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Wajib isi minimal salah satu bukti atau nomor referensi.',
                      style: TextStyle(fontSize: 11, color: Colors.black54),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: reasonController,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
                ),
                if (validationMessage != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      validationMessage!,
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final proofUrl = proofUrlController.text.trim();
                final reference = referenceController.text.trim();
                if (evidenceRequired && proofUrl.isEmpty && reference.isEmpty) {
                  setDialogState(() {
                    validationMessage = 'Bukti transfer atau referensi wajib diisi.';
                  });
                  return;
                }
                Navigator.pop(dialogContext, <String, String>{
                  'reason': reasonController.text.trim(),
                  'proofUrl': proofUrl,
                  'reference': reference,
                });
              },
              child: const Text('Lanjutkan'),
            ),
          ],
        ),
      ),
    );

    reasonController.dispose();
    proofUrlController.dispose();
    referenceController.dispose();
    if (form == null) return;

    try {
      final result = await WithdrawalService().reviewWithdrawal(
        requestId: requestId,
        action: action,
        reason: form['reason'] ?? '',
        transferProofUrl: form['proofUrl'] ?? '',
        transferReference: form['reference'] ?? '',
      );
      if (!mounted) return;
      setState(() => _withdrawalsFuture = WithdrawalService().getAdminWithdrawals());
      final status = (result['status'] ?? '').toString();
      _msg(
        status == 'PAID'
            ? 'Penarikan selesai. Saldo didebit dan bukti transfer tersimpan.'
            : status == 'REJECTED'
                ? 'Penarikan ditolak. Reservasi saldo sudah dilepas.'
                : 'Penarikan disetujui. Reservasi saldo tetap ditahan hingga transfer selesai.',
      );
    } on StateError catch (error) {
      _msg(error.message.toString());
    } catch (error) {
      _msg(UserFacingError.message(
        error,
        fallback: 'Gagal memproses penarikan. Periksa status sebelum mencoba kembali.',
      ));
    }
  }

  Widget content() {
    switch (menu) {
      case 0:
        return dashboard();

      case 1:
        return productsPage();

      case 2:
        return transactionPage();

      case 3:
        return usersPage();

      case 4:
        return kycPage();

      case 5:
        return devicesPage();

      case 6:
        return bankPage();

      case 7:
        return announcementPage();

      case 8:
        return withdrawalsPage();

      default:
        return dashboard();
    }
  }

  Widget menuItem(
    IconData icon,
    String title,
    int index,
  ) {
    return ListTile(
      selected:
          menu == index,
      leading:
          Icon(icon),
      title:
          Text(title),
      onTap: () {
        setState(() {
          menu = index;
        });
        _loadCurrentMenu();

        if (MediaQuery.of(context)
                .size
                .width <
            700) {
          Navigator.pop(context);
        }
      },
    );
  }

  Widget adminMenu() {
    return Material(
      child: SafeArea(
        child: ListView(
          children: [
            const DrawerHeader(
              child: Center(
                child: Text(
                  'DESAPAY ADMIN',
                  style:
                      TextStyle(
                    fontSize: 24,
                    fontWeight:
                        FontWeight.bold,
                  ),
                ),
              ),
            ),

            menuItem(
              Icons.dashboard,
              'Dashboard',
              0,
            ),

            menuItem(
              Icons.inventory,
              'Produk PPOB',
              1,
            ),

            menuItem(
              Icons.receipt_long,
              'Transaksi PPOB',
              2,
            ),

            menuItem(
              Icons.people,
              'Pengguna & Saldo',
              3,
            ),

            menuItem(
              Icons.verified_user,
              'KYC',
              4,
            ),

            menuItem(
              Icons.devices,
              'Device Management',
              5,
            ),

            menuItem(
              Icons.account_balance,
              'Mutasi Bank',
              6,
            ),

            menuItem(
              Icons.campaign,
              'Pengumuman / Promo',
              7,
            ),

            menuItem(
              Icons.account_balance_wallet,
              'Penarikan Saldo',
              8,
            ),
          ],
        ),
      ),
    );
  }

  Widget drawer() {
    return Drawer(
      child:
          adminMenu(),
    );
  }

  // =========================================================
  // MESSAGE
  // =========================================================

  void _msg(String text) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(
      SnackBar(
        content:
            Text(text),
      ),
    );
  }

  // =========================================================
  // BUILD
  // =========================================================

  @override
  Widget build(
    BuildContext context,
  ) {
    if (widget.embedded) {
      return Scaffold(body: content());
    }
    return LayoutBuilder(
      builder: (
        _,
        constraints,
      ) {
        final mobile =
            constraints.maxWidth <
                700;

        if (mobile) {
          return Scaffold(
            appBar:
                AppBar(
              title: Text(
                [
                  'Dashboard',
                  'Produk PPOB',
                  'Transaksi PPOB',
                  'Pengguna & Saldo',
                  'KYC',
                  'Device Management',
                  'Mutasi Bank',
                  'Pengumuman / Promo',
                  'Penarikan Saldo',
                ][menu],
              ),
              actions: [
                IconButton(
                  tooltip: 'Kelola Kurir',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CourierManagementScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.delivery_dining),
                ),
                IconButton(
                  tooltip: 'Admin Belanjaku',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const belanjaku_admin.BelanjakuAdminDashboardScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.shopping_basket_outlined),
                ),
                IconButton(
                  onPressed: _loadCurrentMenu,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            drawer:
                drawer(),
            body:
                content(),
          );
        }

        return Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: 245,
                child:
                    adminMenu(),
              ),
              Expanded(
                child:
                    SafeArea(
                  child:
                      content(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
