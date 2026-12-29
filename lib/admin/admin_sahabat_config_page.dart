import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/hybrid_backend_service.dart';

class _ModelDraft {
  final TextEditingController id;
  final TextEditingController label;
  _ModelDraft({String id = '', String label = ''})
      : id = TextEditingController(text: id),
        label = TextEditingController(text: label);
  void dispose() {
    id.dispose();
    label.dispose();
  }

  Map<String, dynamic> toJson() => {
        'id': id.text.trim(),
        'label': label.text.trim().isEmpty ? id.text.trim() : label.text.trim(),
      };
}

class _TierDraft {
  final String id;
  final TextEditingController label;
  final TextEditingController description;
  final TextEditingController flatPriceRp;
  final TextEditingController minChargeRp;
  final TextEditingController ratePer1kTokensRp;
  final TextEditingController holdRp;
  final TextEditingController maxOutputTokens;
  bool paid;
  bool agentMode;
  String pricingMode;
  final List<_ModelDraft> models;

  _TierDraft({
    required this.id,
    String label = '',
    String description = '',
    this.paid = false,
    this.agentMode = false,
    this.pricingMode = 'free',
    int flatPriceRp = 0,
    int minChargeRp = 0,
    int ratePer1kTokensRp = 0,
    int holdRp = 0,
    int maxOutputTokens = 1024,
    List<_ModelDraft>? models,
  })  : label = TextEditingController(text: label),
        description = TextEditingController(text: description),
        flatPriceRp = TextEditingController(text: '$flatPriceRp'),
        minChargeRp = TextEditingController(text: '$minChargeRp'),
        ratePer1kTokensRp = TextEditingController(text: '$ratePer1kTokensRp'),
        holdRp = TextEditingController(text: '$holdRp'),
        maxOutputTokens = TextEditingController(text: '$maxOutputTokens'),
        models = models ?? [];

  factory _TierDraft.fromJson(Map<String, dynamic> raw, {int defaultMaxOutputTokens = 1024}) {
    final rawModels = raw['models'];
    final parsedModels = <_ModelDraft>[];
    if (rawModels is List) {
      for (final item in rawModels) {
        if (item is Map) {
          parsedModels.add(_ModelDraft(
            id: (item['id'] ?? '').toString(),
            label: (item['label'] ?? '').toString(),
          ));
        }
      }
    }
    final tierId = (raw['id'] ?? '').toString();
    final rawLabel = (raw['label'] ?? '').toString();
    final displayLabel = tierId == 'sedang'
        ? 'Plus'
        : (tierId == 'pro' && rawLabel.toLowerCase() == 'pro agent' ? 'Pro' : rawLabel);
    return _TierDraft(
      id: tierId,
      label: displayLabel,
      description: (raw['description'] ?? '').toString(),
      paid: raw['paid'] == true,
      agentMode: raw['agent_mode'] == true,
      pricingMode: (raw['pricing_mode'] ?? (raw['paid'] == true ? 'metered' : 'free')).toString(),
      flatPriceRp: (raw['flat_price_rp'] as num?)?.toInt() ?? 0,
      minChargeRp: (raw['min_charge_rp'] as num?)?.toInt() ?? 0,
      ratePer1kTokensRp: (raw['rate_per_1k_tokens_rp'] as num?)?.toInt() ?? 0,
      holdRp: (raw['hold_rp'] as num?)?.toInt() ?? 0,
      maxOutputTokens: (raw['max_output_tokens'] as num?)?.toInt() ?? defaultMaxOutputTokens,
      models: parsedModels,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label.text.trim(),
        'description': description.text.trim(),
        'paid': paid,
        'agent_mode': agentMode,
        'pricing_mode': paid ? (pricingMode == 'free' ? 'metered' : pricingMode) : 'free',
        'flat_price_rp': int.tryParse(flatPriceRp.text.trim()) ?? 0,
        'min_charge_rp': int.tryParse(minChargeRp.text.trim()) ?? 0,
        'rate_per_1k_tokens_rp': int.tryParse(ratePer1kTokensRp.text.trim()) ?? 0,
        'hold_rp': int.tryParse(holdRp.text.trim()) ?? 0,
        'max_output_tokens': int.tryParse(maxOutputTokens.text.trim()) ?? 1024,
        'models': models.map((m) => m.toJson()).where((m) => (m['id'] as String).isNotEmpty).toList(),
      };

  void dispose() {
    label.dispose();
    description.dispose();
    flatPriceRp.dispose();
    minChargeRp.dispose();
    ratePer1kTokensRp.dispose();
    holdRp.dispose();
    maxOutputTokens.dispose();
    for (final m in models) {
      m.dispose();
    }
  }
}

class AdminSahabatConfigPage extends StatefulWidget {
  const AdminSahabatConfigPage({super.key});
  @override
  State<AdminSahabatConfigPage> createState() => _AdminSahabatConfigPageState();
}

class _AdminSahabatConfigPageState extends State<AdminSahabatConfigPage> {
  final _limit = TextEditingController(text: '20');
  final _context = TextEditingController(text: '6');
  final _freeOutput = TextEditingController(text: '1024');
  final _paidOutput = TextEditingController(text: '4096');
  final _defaultSpendLimit = TextEditingController(text: '5000');
  final _maintenance = TextEditingController();

  final List<_TierDraft> _tiers = [];
  bool _enabled = true;
  bool _loading = true;
  bool _saving = false;
  String _tone = 'santai';
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _limit.dispose();
    _context.dispose();
    _freeOutput.dispose();
    _paidOutput.dispose();
    _defaultSpendLimit.dispose();
    _maintenance.dispose();
    for (final t in _tiers) {
      t.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _call({Map<String, dynamic>? body}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Sesi admin berakhir.');
    final token = await user.getIdToken();
    final res = await HybridBackendService.client.functions.invoke(
      'sahabat-desapay-payg',
      method: body == null ? HttpMethod.get : HttpMethod.post,
      headers: {'Authorization': 'Bearer $token'},
      body: body,
    );
    if (res.data is! Map) throw StateError('Respons konfigurasi tidak valid.');
    final d = Map<String, dynamic>.from(res.data as Map);
    if (res.status < 200 || res.status >= 300) {
      throw StateError(d['error']?.toString() ?? 'Permintaan ditolak.');
    }
    return d;
  }

  void _replaceTiers(dynamic rawTiers) {
    for (final t in _tiers) {
      t.dispose();
    }
    _tiers.clear();
    if (rawTiers is List) {
      for (final item in rawTiers) {
        if (item is Map) {
          _tiers.add(_TierDraft.fromJson(
            Map<String, dynamic>.from(item),
            defaultMaxOutputTokens: item['paid'] == true
                ? (int.tryParse(_paidOutput.text) ?? 4096)
                : (int.tryParse(_freeOutput.text) ?? 1024),
          ));
        }
      }
    }
  }

  Future<void> _load() async {
    try {
      await HybridBackendService.initialize();
      final d = await _call();
      final c = Map<String, dynamic>.from(d['config'] ?? d);
      if (mounted) {
        setState(() {
          _enabled = c['enabled'] == true;
          _limit.text = '${c['daily_limit'] ?? 15}';
          _context.text = '${c['max_context_messages'] ?? 6}';
          _freeOutput.text = '${c['free_max_output_tokens'] ?? c['max_output_tokens'] ?? 1024}';
          _paidOutput.text = '${c['paid_max_output_tokens'] ?? 4096}';
          _defaultSpendLimit.text = '${c['default_daily_spend_limit_rp'] ?? 5000}';
          _tone = (c['default_tone'] ?? 'santai').toString();
          _maintenance.text = (c['maintenance_message'] ?? '').toString();
          _replaceTiers(c['tiers'] ?? d['tiers']);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendlySaveError(Object error) {
    if (error is StateError) return error.message.toString();
    final raw = error.toString().toLowerCase();
    if (raw.contains('403') || raw.contains('forbidden')) {
      return 'Akses ditolak. Gunakan akun Super Admin yang sudah menyelesaikan verifikasi TOTP.';
    }
    if (raw.contains('401') || raw.contains('unauthorized')) {
      return 'Sesi admin tidak valid atau sudah kedaluwarsa. Masuk ulang dan selesaikan verifikasi TOTP.';
    }
    if (raw.contains('429')) {
      return 'Terlalu banyak percobaan. Tunggu sebentar lalu coba simpan kembali.';
    }
    if (raw.contains('timeout') || raw.contains('socketexception') || raw.contains('network')) {
      return 'Koneksi ke server terganggu. Periksa internet lalu coba kembali.';
    }
    return 'Pengaturan belum berhasil disimpan. Data lama tetap dipertahankan; coba kembali sebentar lagi.';
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final tierIds = _tiers.map((tier) => tier.id.toLowerCase()).toSet();
      final hasPlus = tierIds.contains('plus') || tierIds.contains('sedang');
      if (_tiers.length != 4 || !tierIds.contains('gratis') || !tierIds.contains('hemat') || !hasPlus || !tierIds.contains('pro')) {
        throw StateError('Empat tier Gratis, Hemat, Plus, dan Pro wajib tetap tersedia. Tidak ada perubahan yang disimpan.');
      }
      for (final tier in _tiers) {
        if (tier.models.every((model) => model.id.text.trim().isEmpty)) {
          throw StateError('Tier ${tier.label.text.trim()} wajib memiliki minimal satu ID model. Tidak ada perubahan yang disimpan.');
        }
      }
      final configPayload = <String, dynamic>{
        'enabled': _enabled,
        'daily_limit': int.tryParse(_limit.text.trim()) ?? 15,
        'max_context_messages': int.tryParse(_context.text.trim()) ?? 6,
        'max_output_tokens': int.tryParse(_freeOutput.text.trim()) ?? 1024,
        'free_max_output_tokens': int.tryParse(_freeOutput.text.trim()) ?? 1024,
        'paid_max_output_tokens': int.tryParse(_paidOutput.text.trim()) ?? 4096,
        'default_daily_spend_limit_rp': int.tryParse(_defaultSpendLimit.text.trim()) ?? 5000,
        'default_tone': _tone,
        'maintenance_message': _maintenance.text.trim(),
        if (_tiers.isNotEmpty) 'tiers': _tiers.map((t) => t.toJson()).toList(),
      };
      await _call(body: {'action': 'admin_config', 'config': configPayload});
      if (mounted) {
        setState(() => _message = 'Pengaturan Sahabat DesaPay, tier model & tarif berhasil disimpan.');
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Gagal menyimpan: ${_friendlySaveError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _number(String label, TextEditingController c, {required int min, required int max, String? helper}) {
    return TextField(
      controller: c,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        helperText: helper ?? 'Rentang $min–$max',
      ),
    );
  }

  Widget _tierEditor(_TierDraft tier) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        initiallyExpanded: tier.paid,
        title: Row(
          children: [
            Text(
              tier.label.text.trim().isEmpty ? tier.id : tier.label.text.trim(),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 8),
            Chip(
              label: Text(tier.paid ? 'Berbayar' : 'Gratis', style: const TextStyle(fontSize: 11)),
              visualDensity: VisualDensity.compact,
            ),
            if (tier.agentMode) ...[
              const SizedBox(width: 4),
              const Chip(
                label: Text('Agen Coding', style: TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ],
        ),
        subtitle: Text(
          tier.paid
              ? '${tier.pricingMode} · Min Rp${tier.minChargeRp.text} · Rp${tier.ratePer1kTokensRp.text}/1.000 token · ${tier.models.length} model'
              : 'Gratis (kuota harian) · ${tier.models.length} model',
          style: const TextStyle(fontSize: 12),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          TextField(
            controller: tier.label,
            decoration: const InputDecoration(labelText: 'Nama tier (tampil ke user)', border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: tier.description,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Deskripsi singkat (tampil ke user)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          _number(
            'Maksimum output token',
            tier.maxOutputTokens,
            min: tier.paid ? 256 : 64,
            max: 1000000,
            helper: 'Batas khusus tier ini; pengaturan tier lain tidak ikut berubah.',
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mode Berbayar (Potong Saldo)'),
            value: tier.paid,
            onChanged: (v) => setState(() => tier.paid = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mode Agen / Coding'),
            value: tier.agentMode,
            onChanged: (v) => setState(() => tier.agentMode = v),
          ),
          if (tier.paid) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: tier.pricingMode == 'free' ? 'metered' : tier.pricingMode,
              decoration: const InputDecoration(labelText: 'Skema Harga', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'metered', child: Text('Meteran (per 1.000 token)')),
                DropdownMenuItem(value: 'flat', child: Text('Flat per pesan')),
              ],
              onChanged: (v) => setState(() => tier.pricingMode = v ?? 'metered'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _number('Harga Flat (Rp)', tier.flatPriceRp, min: 0, max: 1000000, helper: 'Untuk skema flat')),
                const SizedBox(width: 10),
                Expanded(child: _number('Min. Charge (Rp)', tier.minChargeRp, min: 0, max: 1000000, helper: 'Biaya minimum')),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _number('Tarif / 1.000 token (Rp)', tier.ratePer1kTokensRp,
                      min: 0, max: 1000000, helper: 'Harga token keluar/masuk'),
                ),
                const SizedBox(width: 10),
                Expanded(child: _number('Hold Awal (Rp)', tier.holdRp, min: 0, max: 1000000, helper: 'Reservasi sebelum jawab')),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Daftar Model', style: TextStyle(fontWeight: FontWeight.w700)),
              TextButton.icon(
                onPressed: () => setState(() => tier.models.add(_ModelDraft())),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Tambah model'),
              ),
            ],
          ),
          for (var i = 0; i < tier.models.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: tier.models[i].id,
                      decoration: const InputDecoration(
                        labelText: 'ID Model Backend',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: tier.models[i].label,
                      decoration: const InputDecoration(
                        labelText: 'Nama Tampilan User',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Hapus model',
                    onPressed: () {
                      final removed = tier.models.removeAt(i);
                      removed.dispose();
                      setState(() {});
                    },
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text('Sahabat DesaPay · AI', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        const Text(
          'Atur kuota, panjang jawaban gratis/berbayar, harga token, dan daftar model langsung dari sini tanpa coding. '
          'Hanya Super Admin dengan TOTP yang dapat menyimpan perubahan.',
        ),
        const SizedBox(height: 18),
        if (_loading) const LinearProgressIndicator(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Aktifkan Sahabat DesaPay', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Toggle global untuk seluruh pengguna.'),
          value: _enabled,
          onChanged: _loading ? null : (v) => setState(() => _enabled = v),
        ),
        const SizedBox(height: 12),
        _number('Kuota chat gratis per pengguna / hari', _limit, min: 0, max: 500),
        const SizedBox(height: 12),
        _number('Maksimum pesan konteks', _context, min: 1, max: 12),
        const SizedBox(height: 12),
        _number('Maksimum output token (Mode Gratis)', _freeOutput, min: 64, max: 1000000, helper: 'Admin dapat mengatur hingga 1.000.000; batas akhir tetap mengikuti model AI.'),
        const SizedBox(height: 12),
        _number('Maksimum output token (Mode Berbayar / Agen)', _paidOutput, min: 256, max: 1000000, helper: 'Admin dapat mengatur hingga 1.000.000; batas akhir tetap mengikuti model AI.'),
        const SizedBox(height: 12),
        _number('Batas pengeluaran AI harian default (Rp)', _defaultSpendLimit, min: 0, max: 1000000),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _tone,
          decoration: const InputDecoration(labelText: 'Gaya bahasa default', border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'santai', child: Text('Santai')),
            DropdownMenuItem(value: 'seimbang', child: Text('Seimbang')),
            DropdownMenuItem(value: 'solutif', child: Text('Solutif')),
          ],
          onChanged: (v) => setState(() => _tone = v ?? 'santai'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _maintenance,
          maxLength: 240,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Pesan perawatan', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 22),
        const Text(
          'Pengaturan Tier, Model & Harga Token',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Ubah nama tampilan, deskripsi, tarif per 1.000 token, harga flat, hold awal, serta tambah/hapus model sesuai kebutuhan.',
        ),
        const SizedBox(height: 12),
        for (final tier in _tiers) _tierEditor(tier),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _saving || _loading ? null : _save,
          icon: const Icon(Icons.save),
          label: Text(_saving ? 'Menyimpan…' : 'Simpan konfigurasi'),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_message!),
          ),
      ],
    );
  }
}
