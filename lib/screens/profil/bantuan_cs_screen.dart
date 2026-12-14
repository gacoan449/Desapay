import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../config/app_tokens.dart';

class BantuanCsScreen extends StatefulWidget {
  const BantuanCsScreen({super.key});

  @override
  State<BantuanCsScreen> createState() => _BantuanCsScreenState();
}

class _BantuanCsScreenState extends State<BantuanCsScreen> {
  final TextEditingController _pesanController = TextEditingController();
  bool _isLoading = false;

  AppTokens get _tokens => Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  Future<void> _kirimTiket() async {
    if (_pesanController.text.trim().isEmpty) return;
    setState(() => _isLoading = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw StateError("Silakan login kembali untuk mengirim keluhan.");
      }

      final pesan = _pesanController.text.trim();
      if (pesan.isEmpty || pesan.length > 2000) {
        throw StateError("Pesan harus berisi 1–2000 karakter.");
      }

      await FirebaseFirestore.instance.collection("keluhan_pelanggan").add({
        "uid": user.uid,
        "namaUser": user.displayName ?? "Pengguna DesaPay",
        "phoneUser": user.phoneNumber ?? user.email ?? "-",
        "pesan": pesan,
        "status": "Pending",
        "waktuMasuk": FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      _pesanController.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Pesan terkirim ke Admin. Mohon tunggu balasan.", style: TextStyle(color: Theme.of(context).colorScheme.onPrimary)), backgroundColor: _tokens.success));
      Navigator.pop(context);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Gagal mengirim: $e", style: TextStyle(color: Theme.of(context).colorScheme.onPrimary)), backgroundColor: _tokens.danger));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(title: const Text("Pusat Bantuan CS", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)), backgroundColor: tokens.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Ada kendala transaksi?", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: tokens.textMain)),
            const SizedBox(height: 8),
            Text("Tuliskan detail masalah Anda. Tim CS kami akan segera mengeceknya ke sistem.", style: TextStyle(color: tokens.textSub, fontSize: 13)),
            const SizedBox(height: 24),
            TextField(
              controller: _pesanController,
              maxLines: 5,
              decoration: InputDecoration(
                hintText: "Contoh: Saldo pulsa saya belum masuk padahal sudah terpotong Rp 50.000",
                filled: true,
                fillColor: tokens.field,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: tokens.border)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: tokens.primary)),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: tokens.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: _isLoading ? null : _kirimTiket,
                child: _isLoading ? CircularProgressIndicator(color: Theme.of(context).colorScheme.onPrimary) : Text("KIRIM KE ADMIN", style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onPrimary)),
              ),
            )
          ],
        ),
      ),
    );
  }
}
