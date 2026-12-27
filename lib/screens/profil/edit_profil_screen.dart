import 'dart:io';
import 'package:flutter/material.dart';

import '../../config/app_tokens.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';

import '../../widgets/menu_item.dart';
import '../../services/hybrid_backend_service.dart';

class EditProfilScreen extends StatefulWidget {
  const EditProfilScreen({super.key});

  @override
  State<EditProfilScreen> createState() => _EditProfilScreenState();
}

class _EditProfilScreenState extends State<EditProfilScreen> {
  AppTokens get _tokens =>
      Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  final TextEditingController _namaController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ImagePicker _picker = ImagePicker();

  bool _isLoading = false;
  
  // Data dari Firestore
  String _kycStatus = "Belum"; // Belum, Pending, Terverifikasi, Ditolak
  String? _fotoProfilUrl;
  String? _fotoProfilStoragePath;
  String? _fotoKtpUrl;
  String? _fotoSelfieUrl;
  String? _fotoKtpStoragePath;
  String? _fotoSelfieStoragePath;

  // File lokal yang baru dipilih pengguna (sebelum diupload)
  File? _imageProfilBaru;
  File? _imageKtpBaru;
  File? _imageSelfieBaru;

  @override
  void initState() {
    super.initState();
    _loadDataPengguna();
  }

  @override
  void dispose() {
    _namaController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _loadDataPengguna() async {
    final User? user = _auth.currentUser;
    if (user == null) return;
    
    try {
      final doc = await _firestore.collection("users").doc(user.uid).get();
      if (!doc.exists || !mounted) return;

      final data = doc.data()!;
      final ktpValue = data["fotoKtp"]?.toString();
      final selfieValue = data["fotoSelfie"]?.toString();
      final profileValue = data["fotoProfil"]?.toString();
      final profilePreview = await _resolvePrivatePreview(profileValue, 'profile-images');
      final ktpPreview = await _resolveKycPreview(ktpValue);
      final selfiePreview = await _resolveKycPreview(selfieValue);
      if (!mounted) return;
      setState(() {
        _namaController.text = data["nama"] ?? user.displayName ?? "";
        _emailController.text = data["email"] ?? user.email ?? "";
        _phoneController.text = data["phone"] ?? user.phoneNumber ?? "";
        
        _fotoProfilStoragePath = _isStoragePath(profileValue) ? profileValue : null;
        _fotoProfilUrl = profilePreview;
        _fotoKtpStoragePath = _isStoragePath(ktpValue) ? ktpValue : null;
        _fotoSelfieStoragePath = _isStoragePath(selfieValue) ? selfieValue : null;
        _fotoKtpUrl = ktpPreview;
        _fotoSelfieUrl = selfiePreview;
        _kycStatus = data["kycStatus"] ?? "Belum";
      });
    } catch (e) {
      debugPrint("Error loading user data: $e");
    }
  }

  /// Fungsi untuk memilih gambar dari Galeri atau Kamera
  Future<void> _pilihGambar(String tipe) async {
    final XFile? image = await _picker.pickImage(
      source: tipe == 'profil' ? ImageSource.gallery : ImageSource.camera,
      imageQuality: 70, // Kompresi agar tidak memberatkan server
    );

    if (image != null) {
      setState(() {
        if (tipe == 'profil') _imageProfilBaru = File(image.path);
        if (tipe == 'ktp') _imageKtpBaru = File(image.path);
        if (tipe == 'selfie') _imageSelfieBaru = File(image.path);
      });
    }
  }

  bool _isStoragePath(String? value) => value != null && value.isNotEmpty && !value.startsWith('http');

  Future<String?> _resolveKycPreview(String? value) async {
    return _resolvePrivatePreview(value, 'user-files');
  }

  Future<String?> _resolvePrivatePreview(String? value, String bucket) async {
    if (!_isStoragePath(value)) return value;
    try {
      return await HybridBackendService.createPrivateFileUrl(value!, bucket: bucket);
    } catch (_) {
      return null;
    }
  }

  /// Uploads profile photos and KYC documents into the owner's private folder.
  Future<String?> _uploadKeStorage(File file, String bucket, String path, {required bool public}) async {
    try {
      return await HybridBackendService.uploadStorageFile(
        bucket: bucket, path: path, file: file,
        contentType: 'image/jpeg', public: public,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _simpanPerubahan() async {
    final String namaTrim = _namaController.text.trim();
    final String emailTrim = _emailController.text.trim();
    final String phoneTrim = _phoneController.text.trim();

    if (namaTrim.isEmpty || emailTrim.isEmpty || phoneTrim.isEmpty) {
      _tampilkanSnackBar("Semua data teks wajib diisi", isError: true);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final User? user = _auth.currentUser;
      if (user != null) {
        String? finalProfilUrl = _fotoProfilStoragePath ?? _fotoProfilUrl;
        String? finalKtpUrl = _fotoKtpStoragePath ?? _fotoKtpUrl;
        String? finalSelfieUrl = _fotoSelfieStoragePath ?? _fotoSelfieUrl;
        

        // 1. Upload Foto Profil jika ada yang baru
        if (_imageProfilBaru != null) {
          final path = '${user.uid}/profiles/profil_${DateTime.now().millisecondsSinceEpoch}.jpg';
          final uploaded = await _uploadKeStorage(_imageProfilBaru!, 'profile-images', path, public: false);
          final preview = uploaded == null ? null : await _resolvePrivatePreview(path, 'profile-images');
          if (preview == null) throw StateError("Gagal mengunggah foto profil.");
          finalProfilUrl = path;
          _fotoProfilStoragePath = path;
          _fotoProfilUrl = preview;
        }

        // 2. Upload KTP jika ada yang baru
        if (_imageKtpBaru != null) {
          final path = '${user.uid}/kyc/ktp_${DateTime.now().millisecondsSinceEpoch}.jpg';
          final url = await _uploadKeStorage(_imageKtpBaru!, 'user-files', path, public: false);
          if (url == null) throw StateError("Gagal mengunggah foto KTP.");
          finalKtpUrl = path;
          _fotoKtpStoragePath = path;
          _fotoKtpUrl = await _resolveKycPreview(path);
        }

        // 3. Upload Selfie jika ada yang baru
        if (_imageSelfieBaru != null) {
          final path = '${user.uid}/kyc/selfie_${DateTime.now().millisecondsSinceEpoch}.jpg';
          final url = await _uploadKeStorage(_imageSelfieBaru!, 'user-files', path, public: false);
          if (url == null) throw StateError("Gagal mengunggah foto selfie.");
          finalSelfieUrl = path;
          _fotoSelfieStoragePath = path;
          _fotoSelfieUrl = await _resolveKycPreview(path);
        }

        // 4. Simpan semua data & URL foto ke Firestore
        await user.updateDisplayName(namaTrim);
        final updateData = <String, dynamic>{
          "nama": namaTrim,
          "email": emailTrim,
          "phone": phoneTrim,
          "fotoProfil": finalProfilUrl,
          "fotoKtp": finalKtpUrl,
          "fotoSelfie": finalSelfieUrl,
        };

        final dokumenKycLengkap =
            finalKtpUrl != null && finalKtpUrl.isNotEmpty &&
            finalSelfieUrl != null && finalSelfieUrl.isNotEmpty;
        final adaDokumenBaru =
            _imageKtpBaru != null || _imageSelfieBaru != null;
        final statusSudahTerverifikasi =
            _kycStatus.toUpperCase() == "TERVERIFIKASI" ||
            _kycStatus.toUpperCase() == "APPROVED";

        // Client hanya boleh mengajukan status Pending, tidak dapat menyetujui KYC.
        if (dokumenKycLengkap && adaDokumenBaru && !statusSudahTerverifikasi) {
          updateData["kycStatus"] = "Pending";
        }

        await _firestore.collection("users").doc(user.uid).update(updateData);

        if (!mounted) return;
        _tampilkanSnackBar("Data Profil & Dokumen berhasil disimpan!", isError: false);
        Navigator.pop(context, true); 
      }
    } catch (e) {
      if (!mounted) return;
      _tampilkanSnackBar("Gagal menyimpan data: $e", isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _tampilkanSnackBar(String pesan, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(pesan, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white))),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        backgroundColor: isError ? _tokens.danger : _tokens.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _tokens.background, 
      appBar: AppBar(
        elevation: 0,
        backgroundColor: _tokens.primary,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: Text("Ubah Data Profil", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        leading: IconButton(icon: Icon(Icons.arrow_back_ios_new_rounded, size: 20), onPressed: () => Navigator.pop(context)),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          children: [
            // FOTO PROFIL SECTION
            Center(
              child: Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: _tokens.shadow.withOpacity(0.06), blurRadius: 14, offset: const Offset(0, 6))],
                    ),
                    child: CircleAvatar(
                      radius: 46,
                      backgroundColor: _tokens.primary.withOpacity(0.08),
                      // Tampilkan gambar baru, atau gambar dari internet, atau ikon default
                      backgroundImage: _imageProfilBaru != null 
                          ? FileImage(_imageProfilBaru!) 
                          : (_fotoProfilUrl != null ? NetworkImage(_fotoProfilUrl!) : null) as ImageProvider?,
                      child: (_imageProfilBaru == null && _fotoProfilUrl == null) 
                          ? Icon(Icons.person_rounded, size: 54, color: _tokens.primary) 
                          : null,
                    ),
                  ),
                  Positioned(
                    bottom: 2, right: 2,
                    child: CustomBounce(
                      onTap: () => _pilihGambar('profil'),
                      child: Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(color: _tokens.warning, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                        child: Icon(Icons.camera_alt_rounded, size: 16, color: Colors.white),
                      ),
                    ),
                  )
                ],
              ),
            ),
            
            const SizedBox(height: 32),

            // FORM DATA DIRI
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(24),
                boxShadow: [BoxShadow(color: _tokens.shadow.withOpacity(0.04), blurRadius: 16, offset: const Offset(0, 6))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildModernTextField(controller: _namaController, label: "Nama Lengkap (Sesuai KTP)", hint: "Masukkan nama lengkap", icon: Icons.person_outline_rounded),
                  const SizedBox(height: 20),
                  _buildModernTextField(controller: _emailController, label: "Alamat Email Aktif", hint: "contoh@domain.com", icon: Icons.email_outlined, type: TextInputType.emailAddress),
                  const SizedBox(height: 20),
                  _buildModernTextField(controller: _phoneController, label: "Nomor Handphone Terdaftar", hint: "Contoh: 08xxxxxxxxxx", icon: Icons.phone_android_rounded, type: TextInputType.phone),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // DOKUMEN KYC (KTP & SELFIE) SECTION
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _kycStatus == "Terverifikasi" ? _tokens.success : 
                         _kycStatus == "Pending" ? _tokens.warning : _tokens.danger.withOpacity(0.5), 
                  width: 1.5
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Builder(
                        builder: (context) {
                          final upper = _kycStatus.trim().toUpperCase();
                          final isVerified = upper == "TERVERIFIKASI" || upper == "APPROVED";
                          final isPending = upper == "PENDING";
                          final isRejected = upper == "REJECTED" || upper == "DITOLAK";
                          return Expanded(
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isVerified ? _tokens.success.withOpacity(0.1) : _tokens.warning.withOpacity(0.1),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isVerified ? Icons.verified_user_rounded : Icons.pending_actions_rounded,
                                    color: isVerified ? _tokens.success : _tokens.warning,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text("Verifikasi Identitas (KYC)", style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _tokens.textMain)),
                                      Text(
                                        "Status: ${isVerified ? 'Terverifikasi' : isPending ? 'Pending' : isRejected ? 'Ditolak' : 'Belum'}",
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isVerified ? _tokens.success : _tokens.warning),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  Builder(
                    builder: (context) {
                      final upper = _kycStatus.trim().toUpperCase();
                      final isVerified = upper == "TERVERIFIKASI" || upper == "APPROVED";
                      final isPending = upper == "PENDING";
                      final isRejectedOrEmpty = upper.isEmpty || upper == "BELUM" || upper == "DITOLAK" || upper == "REJECTED";
                      if (isRejectedOrEmpty) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("Upload foto KTP dan Selfie memegang KTP agar Anda bisa menikmati limit saldo yang lebih besar.", style: TextStyle(fontSize: 12, color: _tokens.textSub)),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildUploadBox("Foto e-KTP", _imageKtpBaru, _fotoKtpUrl, () => _pilihGambar('ktp')),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _buildUploadBox("Selfie + KTP", _imageSelfieBaru, _fotoSelfieUrl, () => _pilihGambar('selfie')),
                                ),
                              ],
                            ),
                          ],
                        );
                      }
                      if (isPending) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text("Data dokumen Anda sedang diperiksa oleh Admin. Mohon tunggu.", textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: _tokens.textSub)),
                          ),
                        );
                      }
                      if (isVerified) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text("Akun Anda telah Terverifikasi. Identitas Anda aman terlindungi.", textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _tokens.success)),
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ],
              ),
            ),

            const SizedBox(height: 36),

            // TOMBOL SIMPAN
            CustomBounce(
              onTap: _simpanPerubahan,
              isDisabled: _isLoading,
              child: Container(
                width: double.infinity,
                height: 54,
                decoration: BoxDecoration(
                  color: _isLoading ? Colors.grey.shade400 : _tokens.primary,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: _isLoading ? [] : [BoxShadow(color: _tokens.primary.withOpacity(0.24), blurRadius: 14, offset: const Offset(0, 6))],
                ),
                alignment: Alignment.center,
                child: _isLoading
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                    : Text("SIMPAN PERUBAHAN & UPLOAD", style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: 0.5)),
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildUploadBox(String title, File? newImage, String? oldUrl, VoidCallback onTap) {
    return CustomBounce(
      onTap: onTap,
      child: Container(
        height: 100,
        decoration: BoxDecoration(
          color: _tokens.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _tokens.field, width: 2),
          image: newImage != null 
              ? DecorationImage(image: FileImage(newImage), fit: BoxFit.cover)
              : (oldUrl != null ? DecorationImage(image: NetworkImage(oldUrl), fit: BoxFit.cover) : null),
        ),
        alignment: Alignment.center,
        child: (newImage == null && oldUrl == null)
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.camera_alt_rounded, color: _tokens.textSub, size: 24),
                  const SizedBox(height: 4),
                  Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _tokens.textSub)),
                ],
              )
            : Container( // Overlay gelap tipis agar tombol ganti terlihat
                width: double.infinity, height: double.infinity,
                decoration: BoxDecoration(color: Colors.black.withOpacity(0.4), borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Text("Ganti", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
              ),
      ),
    );
  }

  Widget _buildModernTextField({required TextEditingController controller, required String label, required String hint, required IconData icon, TextInputType type = TextInputType.text}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _tokens.textSub, letterSpacing: 0.2)),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          keyboardType: type,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tokens.textMain),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: Colors.grey, fontWeight: FontWeight.normal),
            prefixIcon: Icon(icon, color: _tokens.primary, size: 20),
            filled: true,
            fillColor: _tokens.background,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
      ],
    );
  }
}
