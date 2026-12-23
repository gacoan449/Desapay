import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../core/errors/user_facing_error.dart';

const _blue = Color(0xFF1769D2);

class AdminGamesPage extends StatefulWidget {
  const AdminGamesPage({super.key});
  @override
  State<AdminGamesPage> createState() => _AdminGamesPageState();
}

class _AdminGamesPageState extends State<AdminGamesPage> {
  final _db = FirebaseFirestore.instance;

  static const List<Map<String, dynamic>> _builtInGames = [
    {
      'id': 'mancing',
      'title': 'Mancing di Kali Desa',
      'description': 'Lempar kail, tunggu sambaran, dan tarik ikan.',
      'template': 'mancing',
      'rewardPerTap': 5,
      'dailyLimit': 40,
      'soundProfile': 'soft',
      'enabled': true,
      'totalPlayers': 0,
      'totalCoinsAwarded': 0,
      'imageAsset': 'assets/games/mancing_di_kali_desa.png',
      'isBuiltIn': true,
    },
    {
      'id': 'desamart',
      'title': 'DesaMart',
      'description': 'Layani pembeli dan kembangkan lapak sayur.',
      'template': 'desamart',
      'rewardPerTap': 5,
      'dailyLimit': 100,
      'soundProfile': 'default',
      'enabled': true,
      'totalPlayers': 0,
      'totalCoinsAwarded': 0,
      'imageAsset': 'assets/games/desamart.png',
      'isBuiltIn': true,
    },
    {
      'id': 'lumbung_padi',
      'title': 'Lumbung Padi Desa',
      'description': 'Rawat sawah sampai panen gabah menjadi koin.',
      'template': 'lumbung_padi',
      'rewardPerTap': 5,
      'dailyLimit': 60,
      'soundProfile': 'default',
      'enabled': true,
      'totalPlayers': 0,
      'totalCoinsAwarded': 0,
      'imageAsset': 'assets/games/lumbung_padi_desa.png',
      'isBuiltIn': true,
    },
  ];

  List<Map<String, dynamic>> _composeGames(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> remoteDocs,
  ) {
    final remote = {
      for (final doc in remoteDocs) doc.id: doc.data(),
    };
    final games = <Map<String, dynamic>>[];
    for (final preset in _builtInGames) {
      final id = preset['id'] as String;
      games.add({...preset, ...?remote[id], 'id': id, 'isBuiltIn': true});
      remote.remove(id);
    }
    for (final entry in remote.entries) {
      games.add({...entry.value, 'id': entry.key, 'isBuiltIn': false});
    }
    return games;
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: _db.collection('desapay_games').snapshots(),
    builder: (context, snapshot) {
      // Built-in games are local Flutter configuration. Firestore is optional
      // and only supplies admin overrides / additional games.
      final games = _composeGames(snapshot.data?.docs ?? const []);
      final totalCoins = games.fold<int>(
        0,
        (sum, game) => sum + ((game['totalCoinsAwarded'] as num?)?.toInt() ?? 0),
      );
      return ListView(padding: const EdgeInsets.all(22), children: [
        Row(children: [
          const Expanded(child: Text('Mini Game & Koin', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
          OutlinedButton.icon(onPressed: _editRedemption, icon: const Icon(Icons.redeem), label: const Text('Atur penukaran')),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.add), label: const Text('Tambah game')),
        ]),
        const SizedBox(height: 18),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _metric('Game terdaftar', '${games.length}', Icons.videogame_asset_rounded),
          _metric('Game aktif', '${games.where((g) => g['enabled'] == true).length}', Icons.play_circle_outline),
          _metric('Koin dibagikan', totalCoins.toString(), Icons.monetization_on_outlined),
        ]),
        const SizedBox(height: 20),
        _coinEconomyCard(),
        const SizedBox(height: 20),
        _redemptionQueue(),
        const SizedBox(height: 20),
        const Text('Daftar permainan', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 10),
        if (snapshot.hasError)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Game bawaan tetap tersedia. Konfigurasi game tambahan belum dapat dimuat karena izin Firestore.',
              style: TextStyle(color: Colors.orange),
            ),
          ),
        for (final game in games) _game(game['id'] as String, game),
      ]);
    },
  );

  Widget _coinEconomyCard() => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    stream: _db.collection('game_settings').doc('coin_economy').snapshots(),
    builder: (context, snapshot) {
      final data = snapshot.data?.data() ?? const <String, dynamic>{};
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Ekonomi Koin Global', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Plafon hadiah, kurs, pemakaian checkout, dan masa berlaku koin.', style: TextStyle(color: Colors.black54, fontSize: 12)),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 10, children: [
              _economyValue('daily_coin_cap', 'Plafon gratis / akun / hari', data['daily_coin_cap'] ?? 20, 'koin'),
              _economyValue('random_coin_min', 'Hadiah acak minimum', data['random_coin_min'] ?? 2, 'koin'),
              _economyValue('random_coin_max', 'Hadiah acak maksimum', data['random_coin_max'] ?? 5, 'koin'),
              _economyValue('coin_to_idr_rate', 'Nilai 1 koin', data['coin_to_idr_rate'] ?? 10, 'rupiah'),
              _economyValue('max_coin_usage_percent', 'Maks. pemakaian transaksi', data['max_coin_usage_percent'] ?? 20, '%'),
              _economyValue('coin_expiry_days', 'Masa berlaku koin', data['coin_expiry_days'] ?? 30, 'hari'),
            ]),
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerRight, child: FilledButton.icon(
              onPressed: _editCoinEconomy,
              icon: const Icon(Icons.tune_rounded),
              label: const Text('Ubah aturan ekonomi'),
            )),
          ]),
        ),
      );
    },
  );

  Widget _economyValue(String key, String label, Object value, String suffix) => SizedBox(
    width: 190,
    child: InputDecorator(
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
      child: Text('$value $suffix', style: const TextStyle(fontWeight: FontWeight.w800)),
    ),
  );

  Future<void> _editCoinEconomy() async {
    final ref = _db.collection('game_settings').doc('coin_economy');
    final current = (await ref.get()).data() ?? const <String, dynamic>{};
    final controllers = <String, TextEditingController>{
      'daily_coin_cap': TextEditingController(text: (current['daily_coin_cap'] ?? 20).toString()),
      'random_coin_min': TextEditingController(text: (current['random_coin_min'] ?? 2).toString()),
      'random_coin_max': TextEditingController(text: (current['random_coin_max'] ?? 5).toString()),
      'coin_to_idr_rate': TextEditingController(text: (current['coin_to_idr_rate'] ?? 10).toString()),
      'max_coin_usage_percent': TextEditingController(text: (current['max_coin_usage_percent'] ?? 20).toString()),
      'coin_expiry_days': TextEditingController(text: (current['coin_expiry_days'] ?? 30).toString()),
    };
    const labels = {
      'daily_coin_cap': 'Plafon koin gratis per akun per hari',
      'random_coin_min': 'Hadiah acak minimum',
      'random_coin_max': 'Hadiah acak maksimum',
      'coin_to_idr_rate': 'Nilai rupiah per 1 koin',
      'max_coin_usage_percent': 'Maksimal pemakaian koin (%)',
      'coin_expiry_days': 'Masa berlaku koin (hari)',
    };
    try {
      final save = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Aturan ekonomi koin'),
        content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final entry in controllers.entries) TextField(
            controller: entry.value,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: labels[entry.key]),
          ),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Simpan aturan')),
        ],
      ));
      if (save != true) return;
      final values = {for (final entry in controllers.entries) entry.key: int.tryParse(entry.value.text.trim()) ?? -1};
      if (values.values.any((v) => v < 1) ||
          values['random_coin_min']! > values['random_coin_max']! ||
          values['max_coin_usage_percent']! > 100 ||
          values['coin_expiry_days']! > 3650) {
        throw StateError('Periksa nilai: semua angka harus positif, minimum tidak boleh melebihi maksimum, dan persentase maksimal 100%.');
      }
      await ref.set({...values, 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? ''}, SetOptions(merge: true));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(UserFacingError.message(error))));
    } finally {
      for (final controller in controllers.values) { controller.dispose(); }
    }
  }

  Widget _metric(String title, String value, IconData icon) => SizedBox(width: 210, child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [Icon(icon, color: _blue, size: 28), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(color: Colors.black54, fontSize: 11)), Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800))]))]))));

  Widget _game(String id, Map<String, dynamic> data) {
    final isBuiltIn = data['isBuiltIn'] == true;
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFEAF3FF),
          child: Icon(_icon(data['template']), color: _blue),
        ),
        title: Text(
          (data['title'] ?? id).toString(),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${isBuiltIn ? 'Game bawaan APK' : 'Game tambahan'} • ${data['template'] ?? '-'} • ${data['rewardPerTap'] ?? 0} koin/aksi • batas ${data['dailyLimit'] ?? 0}/hari • pemain ${data['totalPlayers'] ?? 0} • dibagikan ${data['totalCoinsAwarded'] ?? 0} koin',
        ),
        trailing: Wrap(spacing: 0, children: [
          Switch(
            value: data['enabled'] == true,
            onChanged: isBuiltIn
                ? null
                : (value) => _db.collection('desapay_games').doc(id).update({
                      'enabled': value,
                      'updatedAt': FieldValue.serverTimestamp(),
                      'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? '',
                    }),
          ),
          IconButton(
            tooltip: 'Edit',
            onPressed: () => _edit(id: id, data: data),
            icon: const Icon(Icons.edit_outlined),
          ),
        ]),
      ),
    );
  }

  IconData _icon(Object? template) => switch (template) {'mancing' => Icons.phishing_rounded, 'lumbung_padi' => Icons.agriculture_rounded, _ => Icons.storefront_rounded};

  Widget _redemptionQueue() => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: _db.collection('coin_redemptions').orderBy('createdAt', descending: true).limit(50).snapshots(),
    builder: (context, snapshot) {
      final rows = snapshot.data?.docs ?? [];
      return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Permintaan penukaran koin', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (rows.isEmpty) const Text('Belum ada permintaan penukaran.', style: TextStyle(color: Colors.black54)),
        for (final doc in rows) ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text((doc.data()['rewardTitle'] ?? 'Voucher').toString()),
          subtitle: Text('UID: ${doc.data()['uid']} • ${doc.data()['coinCost']} koin • ${doc.data()['status']}'),
          trailing: doc.data()['status'] == 'FULFILLED'
            ? const Icon(Icons.check_circle, color: Colors.green)
            : TextButton(onPressed: () => _fulfill(doc.id), child: const Text('Proses')),
        ),
      ])));
    },
  );

  Future<void> _fulfill(String id) async {
    final code = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Selesaikan penukaran'),
        content: TextField(controller: code, decoration: const InputDecoration(labelText: 'Kode voucher Belanjaku / promo')),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Tandai selesai'))],
      ));
      if (confirmed != true || code.text.trim().isEmpty) return;
      await _db.collection('coin_redemptions').doc(id).update({
        'status': 'FULFILLED', 'voucherCode': code.text.trim(),
        'processedAt': FieldValue.serverTimestamp(),
        'processedBy': FirebaseAuth.instance.currentUser?.uid ?? '',
      });
    } finally {
      code.dispose();
    }
  }

  Future<void> _editRedemption() async {
    final ref = _db.collection('game_settings').doc('coin_redemption');
    final current = await ref.get();
    final data = current.data() ?? <String, dynamic>{};
    final cost = TextEditingController(text: (data['coinCost'] ?? 1000).toString());
    final value = TextEditingController(text: (data['rewardValue'] ?? 10000).toString());
    final title = TextEditingController(text: (data['rewardTitle'] ?? 'Voucher Belanjaku Rp10.000').toString());
    bool enabled = data['enabled'] == true;
    try {
      final save = await showDialog<bool>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: const Text('Pengaturan penukaran koin'),
        content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Nama hadiah / voucher')),
          TextField(controller: cost, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Biaya koin')),
          TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nilai promo (rupiah)')),
          SwitchListTile(title: const Text('Penukaran aktif'), value: enabled, onChanged: (v) => setDialog(() => enabled = v)),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Simpan'))],
      )));
      if (save != true) return;
      final coinCost = int.tryParse(cost.text) ?? 0;
      final rewardValue = int.tryParse(value.text) ?? 0;
      if (coinCost < 1 || rewardValue < 1 || title.text.trim().isEmpty) throw StateError('Isi hadiah, biaya koin, dan nilai promo dengan benar.');
      await ref.set({
        'enabled': enabled, 'coinCost': coinCost, 'rewardValue': rewardValue,
        'rewardType': 'belanjaku_voucher', 'rewardTitle': title.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? '',
      }, SetOptions(merge: true));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      cost.dispose(); value.dispose(); title.dispose();
    }
  }

  Future<void> _edit({String? id, Map<String, dynamic>? data}) async {
    final title = TextEditingController(text: data?['title']?.toString() ?? '');
    final description = TextEditingController(text: data?['description']?.toString() ?? '');
    final image = TextEditingController(text: data?['imageUrl']?.toString() ?? '');
    final reward = TextEditingController(text: (data?['rewardPerTap'] ?? 5).toString());
    final limit = TextEditingController(text: (data?['dailyLimit'] ?? 50).toString());
    String template = (data?['template'] ?? 'desamart').toString();
    String sound = (data?['soundProfile'] ?? 'default').toString();
    bool enabled = data?['enabled'] != false;
    final formKey = GlobalKey<FormState>();
    try {
      final saved = await showDialog<bool>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: Text(id == null ? 'Tambah mini-game' : 'Edit mini-game'),
        content: SizedBox(width: 520, child: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(controller: title, decoration: const InputDecoration(labelText: 'Judul game'), validator: (v) => v == null || v.trim().isEmpty ? 'Judul wajib diisi' : null),
          TextFormField(controller: description, decoration: const InputDecoration(labelText: 'Deskripsi')),
          DropdownButtonFormField<String>(value: template, decoration: const InputDecoration(labelText: 'Template mekanik'), items: const [DropdownMenuItem(value: 'desamart', child: Text('DesaMart')), DropdownMenuItem(value: 'mancing', child: Text('Mancing')), DropdownMenuItem(value: 'lumbung_padi', child: Text('Lumbung Padi'))], onChanged: (v) => setDialog(() => template = v ?? template)),
          TextFormField(controller: image, decoration: const InputDecoration(labelText: 'URL gambar 2D (HTTPS, rasio 4:3)')),
          TextFormField(controller: reward, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Hadiah koin per aksi'), validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? 'Minimal 1 koin' : null),
          TextFormField(controller: limit, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Batas main harian'), validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? 'Minimal 1 kali' : null),
          DropdownButtonFormField<String>(value: sound, decoration: const InputDecoration(labelText: 'Profil suara'), items: const [DropdownMenuItem(value: 'default', child: Text('Default DesaPay')), DropdownMenuItem(value: 'soft', child: Text('Lembut')), DropdownMenuItem(value: 'arcade', child: Text('Arcade'))], onChanged: (v) => setDialog(() => sound = v ?? sound)),
          SwitchListTile(title: const Text('Game aktif'), value: enabled, onChanged: (v) => setDialog(() => enabled = v)),
        ])))),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')), FilledButton(onPressed: () { if (formKey.currentState!.validate()) Navigator.pop(dialogContext, true); }, child: const Text('Simpan'))],
      )));
      if (saved != true) return;
      final gameId = id ?? _db.collection('desapay_games').doc().id;
      await _db.collection('desapay_games').doc(gameId).set({
        'title': title.text.trim(), 'description': description.text.trim(), 'template': template,
        'imageUrl': image.text.trim(), 'rewardPerTap': int.parse(reward.text), 'dailyLimit': int.parse(limit.text),
        'soundProfile': sound, 'enabled': enabled, 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': 'admin',
        if (id == null) 'createdAt': FieldValue.serverTimestamp(),
        if (id == null) 'totalPlayers': 0, if (id == null) 'totalCoinsAwarded': 0,
      }, SetOptions(merge: true));
    } finally {
      title.dispose(); description.dispose(); image.dispose(); reward.dispose(); limit.dispose();
    }
  }
}
