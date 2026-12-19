import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../config/app_tokens.dart';

class AdminThemeEditorPage extends StatefulWidget {
  const AdminThemeEditorPage({super.key});
  @override
  State<AdminThemeEditorPage> createState() => _AdminThemeEditorPageState();
}

class _AdminThemeEditorPageState extends State<AdminThemeEditorPage> {
  static const _keys = ['primary','secondary','background','surface','textMain','success','warning','danger'];
  final Map<String, TextEditingController> _fields = {};
  final _radius = TextEditingController(text: '20');
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final t = AppTokens.light;
    final colors = <String, Color>{
      'primary': t.primary, 'secondary': t.secondary, 'background': t.background,
      'surface': t.surface, 'textMain': t.textMain, 'success': t.success,
      'warning': t.warning, 'danger': t.danger,
    };
    for (final entry in colors.entries) {
      _fields[entry.key] = TextEditingController(
        text: '#${entry.value.value.toRadixString(16).substring(2).toUpperCase()}',
      );
    }
    _load();
  }

  @override
  void dispose() {
    for (final field in _fields.values) { field.dispose(); }
    _radius.dispose();
    super.dispose();
  }

  Color? _color(String key) {
    final value = _fields[key]?.text.trim() ?? '';
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) return null;
    return Color(int.parse('FF${value.substring(1)}', radix: 16));
  }

  double _luminance(Color color) {
    double channel(int value) {
      final v = value / 255.0;
      return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    }
    return 0.2126 * channel(color.red) + 0.7152 * channel(color.green) + 0.0722 * channel(color.blue);
  }

  double _contrastRatio(Color foreground, Color background) {
    final a = _luminance(foreground), b = _luminance(background);
    return (a > b ? a + 0.05 : b + 0.05) / ((a > b ? b : a) + 0.05);
  }

  List<String> get _contrastFailures {
    final pairs = <({String label, String foreground, String background, double minimum})>[
      (label: 'Teks utama / latar', foreground: 'textMain', background: 'background', minimum: 4.5),
      (label: 'Teks utama / surface', foreground: 'textMain', background: 'surface', minimum: 4.5),
      (label: 'Teks tombol / primary', foreground: 'textMain', background: 'primary', minimum: 4.5),
      (label: 'Success / surface (komponen UI)', foreground: 'success', background: 'surface', minimum: 3),
      (label: 'Warning / surface (komponen UI)', foreground: 'warning', background: 'surface', minimum: 3),
      (label: 'Danger / surface (komponen UI)', foreground: 'danger', background: 'surface', minimum: 3),
      (label: 'Teks / success', foreground: 'textMain', background: 'success', minimum: 4.5),
      (label: 'Teks / warning', foreground: 'textMain', background: 'warning', minimum: 4.5),
      (label: 'Teks / danger', foreground: 'textMain', background: 'danger', minimum: 4.5),
    ];
    final failures = <String>[];
    for (final pair in pairs) {
      final foreground = _color(pair.foreground);
      final background = _color(pair.background);
      if (foreground == null || background == null) {
        failures.add('${pair.label}: warna belum valid (minimal ${pair.minimum}:1)');
        continue;
      }
      final ratio = _contrastRatio(foreground, background);
      if (ratio < pair.minimum) {
        failures.add('${pair.label}: ${ratio.toStringAsFixed(2)}:1 (minimal ${pair.minimum}:1)');
      }
    }
    return failures;
  }

  bool get _contrastValid => _contrastFailures.isEmpty;

  Future<void> _load() async {
    try {
      final doc = await FirebaseFirestore.instance.collection('app_config').doc('theme').get();
      final raw = doc.data()?['live'];
      final tokens = raw is Map ? raw['tokens'] : null;
      if (tokens is Map) {
        for (final key in _keys) {
          if (tokens[key] is String) _fields[key]!.text = tokens[key] as String;
        }
        if (tokens['radiusCard'] is num) _radius.text = (tokens['radiusCard'] as num).toString();
      }
    } catch (error) {
      _error = 'Tema live belum dapat dimuat: $error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> _currentThemeData(double radius) => {
    'enabled': true,
    'live': {
      'enabled': true,
      'tokens': {
        for (final key in _keys) key: _fields[key]!.text.trim().toUpperCase(),
        'radiusCard': radius,
      },
    },
  };

  Future<void> _persistTheme(Map<String, dynamic> theme, {required String note}) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) throw StateError('Sesi admin tidak tersedia.');
    final firestore = FirebaseFirestore.instance;
    final themeRef = firestore.collection('app_config').doc('theme');
    final historyRef = firestore.collection('app_config_history').doc();
    final liveTheme = <String, dynamic>{
      ...theme,
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final batch = firestore.batch();
    batch.set(historyRef, {
      'theme': liveTheme,
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
      'note': note,
    });
    batch.set(themeRef, liveTheme);
    await batch.commit();
  }

  Future<void> _resetToDefault() async {
    final defaults = AppTokens.light;
    final colors = <String, Color>{
      'primary': defaults.primary, 'secondary': defaults.secondary,
      'background': defaults.background, 'surface': defaults.surface,
      'textMain': defaults.textMain, 'success': defaults.success,
      'warning': defaults.warning, 'danger': defaults.danger,
    };
    setState(() {
      for (final entry in colors.entries) {
        _fields[entry.key]!.text = '#${entry.value.value.toRadixString(16).substring(2).toUpperCase()}';
      }
      _radius.text = defaults.radiusCard.toString();
      _error = null;
    });
    await _save();
  }

  Future<void> _rollbackTheme(Map<String, dynamic> snapshot) async {
    final theme = snapshot['theme'];
    if (theme is! Map) return;
    setState(() { _saving = true; _error = null; });
    try {
      await _persistTheme(Map<String, dynamic>.from(theme), note: 'Rollback tema');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = 'Rollback tema gagal: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final radius = double.tryParse(_radius.text);
    if (_keys.any((key) => _color(key) == null) || radius == null || radius < 0 || radius > 48) {
      setState(() => _error = 'Semua warna wajib #RRGGBB dan radius harus 0–48.');
      return;
    }
    if (!_contrastValid) {
      setState(() => _error = 'Penyimpanan diblokir. Perbaiki pasangan kontras berikut:\n- ${_contrastFailures.join('\n- ')}');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await _persistTheme(_currentThemeData(radius), note: 'Perubahan tema');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Token tema berhasil disimpan.')),
      );
    } catch (error) {
      setState(() => _error = 'Gagal menyimpan tema: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final background = _color('background') ?? AppTokens.light.background;
    final surface = _color('surface') ?? AppTokens.light.surface;
    final text = _color('textMain') ?? AppTokens.light.textMain;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Editor Tema Global', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const Text('Berlaku global termasuk halaman transaksi; tidak mengubah alur transaksi atau harga.'),
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 8, children: [
          for (final key in _keys)
            SizedBox(width: 220, child: TextField(
              controller: _fields[key],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: key, border: const OutlineInputBorder()),
            )),
          SizedBox(width: 220, child: TextField(
            controller: _radius, onChanged: (_) => setState(() {}),
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Radius kartu (0–48)', border: OutlineInputBorder()),
          )),
        ]),
        const SizedBox(height: 16),
        Card(child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(18)),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(double.tryParse(_radius.text) ?? 20)),
            child: Text('Pratinjau DesaPay • Teks contoh', style: TextStyle(color: text, fontWeight: FontWeight.w700)),
          ),
        )),
        const SizedBox(height: 8),
        Text(
          _contrastValid
              ? 'Semua pasangan warna memenuhi ambang kontras.'
              : 'Kontras belum memenuhi standar; penyimpanan diblokir.',
          style: TextStyle(color: _contrastValid ? Colors.green : Colors.red, fontWeight: FontWeight.w700),
        ),
        if (!_contrastValid)
          ..._contrastFailures.map((failure) => Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('• $failure', style: const TextStyle(color: Colors.red)),
          )),
        if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        Wrap(spacing: 10, runSpacing: 8, children: [
          FilledButton.icon(onPressed: _saving || !_contrastValid ? null : _save,
            icon: const Icon(Icons.save), label: Text(_saving ? 'Menyimpan...' : 'Simpan tema')),
          OutlinedButton.icon(onPressed: _saving ? null : _resetToDefault,
            icon: const Icon(Icons.restart_alt), label: const Text('Reset ke default')),
        ]),
        const SizedBox(height: 18),
        const Text('Riwayat tema', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('app_config_history')
              .orderBy('updatedAt', descending: true).limit(20).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Riwayat tema belum dapat dimuat.');
            if (!snapshot.hasData) return const LinearProgressIndicator();
            if (snapshot.data!.docs.isEmpty) return const Text('Belum ada riwayat tema.');
            return Column(children: [
              for (final version in snapshot.data!.docs)
                ListTile(
                  title: Text(version.data()['note'] as String? ?? 'Snapshot tema'),
                  subtitle: Text((version.data()['updatedAt'] as Timestamp?)?.toDate().toLocal().toString() ?? 'Waktu belum tersedia'),
                  trailing: TextButton(
                    onPressed: _saving ? null : () => _rollbackTheme(version.data()),
                    child: const Text('Rollback'),
                  ),
                ),
            ]);
          },
        ),
      ],
    );
  }
}

extension on double {
  double pow(double exponent) {
    if (exponent == 2.4) {
      final squared = this * this;
      return squared * squared * (this * 0.4 + 0.6);
    }
    return this;
  }
}
