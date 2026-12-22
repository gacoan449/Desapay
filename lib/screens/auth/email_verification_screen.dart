import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../config/warna.dart';

class EmailVerificationScreen extends StatefulWidget {
  const EmailVerificationScreen({super.key});

  @override
  State<EmailVerificationScreen> createState() => _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  User? get _user => FirebaseAuth.instance.currentUser;

  Future<void> _sendAgain() async {
    final user = _user;
    if (user == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await user.sendEmailVerification();
      if (!mounted) return;
      setState(() {
        _message = 'Tautan verifikasi dikirim ulang. Periksa Kotak Masuk, Spam, dan Promosi.';
        _messageIsError = false;
      });
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.code == 'too-many-requests'
            ? 'Terlalu sering meminta email. Tunggu sebentar lalu coba lagi.'
            : 'Email verifikasi belum dapat dikirim. Periksa koneksi lalu coba lagi.';
        _messageIsError = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'Email verifikasi belum dapat dikirim. Periksa koneksi lalu coba lagi.';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkVerification() async {
    final user = _user;
    if (user == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await user.reload();
      final refreshedUser = FirebaseAuth.instance.currentUser;
      if (refreshedUser == null) {
        throw FirebaseAuthException(code: 'user-not-found');
      }
      await refreshedUser.getIdToken(true);
      if (!mounted) return;
      if (FirebaseAuth.instance.currentUser?.emailVerified == true) {
        setState(() {
          _message = 'Email berhasil diverifikasi. Membuka DesaPay...';
          _messageIsError = false;
        });
      } else {
        setState(() {
          _message = 'Email belum terverifikasi. Buka tautan yang dikirim ke email Anda, lalu tekan tombol ini lagi.';
          _messageIsError = true;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'Status verifikasi belum dapat diperiksa. Periksa koneksi lalu coba lagi.';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    await FirebaseAuth.instance.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final email = _user?.email ?? 'alamat email Anda';
    return Scaffold(
      backgroundColor: WarnaDesaPay.lightBg,
      appBar: AppBar(
        title: const Text('Verifikasi Email'),
        backgroundColor: WarnaDesaPay.primary,
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Card(
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircleAvatar(
                      radius: 38,
                      backgroundColor: Color(0xFFEAF1FF),
                      child: Icon(Icons.mark_email_unread_outlined, size: 42, color: WarnaDesaPay.primary),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Satu langkah lagi!',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Kami mengirim tautan verifikasi ke:',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(email, style: const TextStyle(fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    const Text(
                      'Buka email tersebut dan tekan tautan verifikasi untuk mengaktifkan akun DesaPay. Periksa juga folder Spam atau Promosi.',
                      textAlign: TextAlign.center,
                    ),
                    if (_message != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _message!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _messageIsError ? Colors.red.shade700 : Colors.green.shade700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _checkVerification,
                        icon: const Icon(Icons.verified_outlined),
                        label: const Text('Saya Sudah Verifikasi'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _sendAgain,
                        icon: const Icon(Icons.mark_email_read_outlined),
                        label: const Text('Kirim Ulang Verifikasi'),
                      ),
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 14),
                      const LinearProgressIndicator(),
                    ],
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy ? null : _signOut,
                      child: const Text('Keluar dari akun'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
