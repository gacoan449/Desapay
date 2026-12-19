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

  double get _contrast {
    final text = _color('textMain');
    final bg = _color('background');
    if (text == null || bg == null) return 0;
    final a = _luminance(text), b = _luminance(bg);
    return (a > b ? a + 0.05 : b + 0.05) / ((a > b ? b : a) + 0.05);
  }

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

  Future<void> _save() async {
    final radius = double.tryParse(_radius.text);
    if (_keys.any((key) => _color(key) == null) || radius == null || radius < 0 || radius > 48) {
      setState(() => _error = 'Semua warna wajib #RRGGBB dan radius harus 0–48.');
      return;
    }
    if (_contrast < 4.5) {
      setState(() => _error = 'Gagal WCAG AA: kontras teks/latar ${_contrast.toStringAsFixed(2)}:1, minimum 4.5:1.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await FirebaseFirestore.instance.collection('app_config').doc('theme').set({
        'enabled': true,
        'live': {
          'enabled': true,
          'tokens': {
            for (final key in _keys) key: _fields[key]!.text.trim().toUpperCase(),
            'radiusCard': radius,
          },
        },
        'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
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
        Text('Kontras WCAG AA: ${_contrast.toStringAsFixed(2)}:1 (minimal 4.5:1)',
          style: TextStyle(color: _contrast >= 4.5 ? Colors.green : Colors.red, fontWeight: FontWeight.w700)),
        if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        FilledButton.icon(onPressed: _saving || _contrast < 4.5 ? null : _save,
          icon: const Icon(Icons.save), label: Text(_saving ? 'Menyimpan...' : 'Simpan tema')),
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
