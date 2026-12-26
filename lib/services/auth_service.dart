// =====================================================================
// FILE: lib/services/auth_service.dart
// =====================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'hybrid_backend_service.dart';

/// ===============================================================
/// KONTRAK LAYANAN AUTENTIKASI DESAPAY
/// ===============================================================

abstract class IAuthService {
  User? get currentUser;

  Stream<User?> get authStateChanges;

  Future<String?> login({
    required String email,
    required String password,
  });

  Future<String?> register({
    required String nama,
    required String email,
    required String phone,
    required String password,
  });

  Future<String?> forgotPassword(
    String email,
  );

  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  });

  Future<void> logout();

  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    required Function(
      PhoneAuthCredential,
    ) verificationCompleted,
    required Function(
      FirebaseAuthException,
    ) verificationFailed,
    required Function(
      String,
      int?,
    ) codeSent,
    required Function(
      String,
    ) codeAutoRetrievalTimeout,
  });

  Future<UserCredential?> signInWithPhoneNumber({
    required String verificationId,
    required String smsCode,
  });
}


/// ===============================================================
/// IMPLEMENTASI FIREBASE AUTHENTICATION DESAPAY
/// ===============================================================

class AuthService implements IAuthService {
  final FirebaseAuth _auth =
      FirebaseAuth.instance;

  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;


  // ===============================================================
  // CURRENT USER
  // ===============================================================

  @override
  User? get currentUser =>
      _auth.currentUser;


  // ===============================================================
  // AUTH STATE
  // ===============================================================

  @override
  Stream<User?> get authStateChanges =>
      _auth.authStateChanges();


  // ===============================================================
  // LOGIN
  // ===============================================================

  @override
  Future<String?> login({
    required String email,
    required String password,
  }) async {
    final String emailTrim =
        email.trim();

    final String passwordTrim =
        password.trim();

    if (emailTrim.isEmpty ||
        passwordTrim.isEmpty) {
      return "Email dan password wajib diisi.";
    }

    try {
      final UserCredential credential =
          await _auth.signInWithEmailAndPassword(
        email: emailTrim,
        password: passwordTrim,
      );

      if (credential.user == null) {
        return "Login gagal. Data sesi pengguna tidak ditemukan.";
      }

      // Explicitly start FCM registration after a successful sign-in.
      // Failure is logged by HybridBackendService and never blocks login.
      unawaited(HybridBackendService.registerCurrentDevice(force: true));

      return null;
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case "user-not-found":
        case "invalid-credential":
          return "Email atau password salah. Silakan periksa kembali.";

        case "wrong-password":
          return "Password yang Anda masukkan salah.";

        case "invalid-email":
          return "Format alamat email tidak valid.";

        case "user-disabled":
          return "Akun Anda telah dinonaktifkan oleh administrator.";

        case "too-many-requests":
          return "Terlalu banyak percobaan login. Silakan coba lagi nanti.";

        case "network-request-failed":
          return "Koneksi internet terputus. Periksa jaringan Anda.";

        case "operation-not-allowed":
          return "Metode login email/password belum diaktifkan.";

        default:
          return e.message ??
              "Terjadi kegagalan saat masuk akun.";
      }
    } catch (_) {
      return "Terjadi kesalahan sistem saat memproses login.";
    }
  }


  // ===============================================================
  // REGISTER
  // ===============================================================

  @override
  Future<String?> register({
    required String nama,
    required String email,
    required String phone,
    required String password,
  }) async {
    User? user;

    final String namaTrim =
        nama.trim();

    final String emailTrim =
        email.trim();

    final String phoneInput =
        phone.trim();

    final String passwordTrim =
        password.trim();

    // -------------------------------------------------------------
    // VALIDASI
    // -------------------------------------------------------------

    if (namaTrim.isEmpty) {
      return "Nama wajib diisi.";
    }

    if (emailTrim.isEmpty) {
      return "Email wajib diisi.";
    }

    if (phoneInput.isEmpty) {
      return "Nomor handphone wajib diisi.";
    }

    if (passwordTrim.length < 6) {
      return "Password minimal 6 karakter.";
    }

    try {
      // ===========================================================
      // FORMAT NOMOR INDONESIA
      // ===========================================================

      String formattedPhone =
          phoneInput
              .replaceAll(
                ' ',
                '',
              );

      if (formattedPhone.startsWith("0")) {
        formattedPhone =
            "+62${formattedPhone.substring(1)}";
      } else if (!formattedPhone.startsWith("+")) {
        if (formattedPhone.startsWith("62")) {
          formattedPhone =
              "+$formattedPhone";
        } else {
          formattedPhone =
              "+$formattedPhone";
        }
      }

      // ===========================================================
      // FIREBASE AUTH
      // ===========================================================

      final UserCredential credential =
          await _auth
              .createUserWithEmailAndPassword(
        email: emailTrim,
        password: passwordTrim,
      );

      user = credential.user;

      if (user == null) {
        return "Gagal membuat akun pengguna.";
      }

      bool userDocCreated = false;
      try {
        // ===========================================================
        // DISPLAY NAME
        // ===========================================================

        await user.updateDisplayName(
          namaTrim,
        );

        // ===========================================================
        // FIRESTORE USER
        // ===========================================================
        //
        // Struktur pengguna:
        //
        // users/{uid}
        //
        // balance = saldo utama DesaPay.
        //
        // role = user
        // ===========================================================

        await _firestore
            .collection("users")
            .doc(user.uid)
            .set({
          "uid": user.uid,

          "nama": namaTrim,

          "name": namaTrim,

          "displayName": namaTrim,

          "email": emailTrim,

          "phone": formattedPhone,

          "balance": 0,

          "poin": 0,

          "member": "Silver",

          "role": "user",

          "fotoProfil": "",

          "fotoKtp": "",

          "fotoSelfie": "",

          "photoUrl": "",

          "ktpUrl": "",

          "selfieUrl": "",

          "kycStatus": "BELUM",

          "status": "Aktif",

          "createdAt":
              FieldValue.serverTimestamp(),

          "updatedAt":
              FieldValue.serverTimestamp(),
        });
        userDocCreated = true;

        // Send the verification link after the account and profile are created.
        // Treat failure here as non-fatal so we don't delete the Auth user
        // and leave an orphaned users/{uid} document (client delete is disallowed).
        try {
          await user.sendEmailVerification();
        } catch (e) {
          debugPrint("[AuthService] sendEmailVerification gagal: ${e.runtimeType}");
        }

        unawaited(HybridBackendService.registerCurrentDevice(force: true));

        return null;
      } catch (_) {
        if (!userDocCreated) {
          try {
            await user.delete();
          } catch (rollbackError) {
            debugPrint("[AuthService] rollback user.delete gagal: ${rollbackError.runtimeType}");
          }
        }
        rethrow;
      }
    } on FirebaseAuthException catch (e) {
      // ==========================================================
      // ERROR AUTH (rollback sudah ditangani bila dokumen belum dibuat)
      // ==========================================================

      switch (e.code) {
        case "email-already-in-use":
          return "Alamat email tersebut sudah terdaftar.";

        case "weak-password":
          return "Keamanan password terlalu lemah.";

        case "invalid-email":
          return "Format alamat email tidak valid.";

        case "operation-not-allowed":
          return "Metode login email/password belum diaktifkan.";

        case "network-request-failed":
          return "Koneksi internet terputus. Periksa jaringan Anda.";

        default:
          debugPrint("[AuthService] register FirebaseAuthException: ${e.code}");
          return "Terjadi kegagalan saat pendaftaran (kode: ${e.code}).";
      }
    } on FirebaseException catch (e) {
      // ==========================================================
      // ERROR FIRESTORE
      // ==========================================================

      debugPrint("[AuthService] register FirebaseException: ${e.code}");
      return "Gagal menyimpan data akun (kode: ${e.code}).";
    } catch (e) {
      // ==========================================================
      // ERROR LAIN
      // ==========================================================

      debugPrint("[AuthService] register unexpected error: ${e.runtimeType}");
      return "Gagal menyimpan data akun (kode: registration_failed).";
    }
  }


  // ===============================================================
  // RESET PASSWORD
  // ===============================================================

  @override
  Future<String?> forgotPassword(
    String email,
  ) async {
    final String emailTrim =
        email.trim();

    if (emailTrim.isEmpty) {
      return "Email wajib diisi.";
    }

    try {
      await _auth.sendPasswordResetEmail(
        email: emailTrim,
      );

      return null;
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case "user-not-found":
          return "Email tidak terdaftar dalam sistem DesaPay.";

        case "invalid-email":
          return "Format alamat email tidak valid.";

        case "network-request-failed":
          return "Koneksi internet terputus. Periksa jaringan Anda.";

        default:
          return e.message ??
              "Gagal mengirimkan email reset password.";
      }
    } catch (_) {
      return "Terjadi kesalahan sistem saat meminta reset password.";
    }
  }


  // ===============================================================
  // CHANGE PASSWORD
  // ===============================================================

  @override
  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final User? user =
        _auth.currentUser;

    if (user == null) {
      return "Sesi akun tidak ditemukan. Silakan login kembali.";
    }

    final String newPasswordTrim =
        newPassword.trim();

    if (newPasswordTrim.length < 6) {
      return "Password baru minimal 6 karakter.";
    }

    final String? email =
        user.email;

    if (email == null ||
        email.isEmpty) {
      return "Email akun tidak tersedia.";
    }

    try {
      // ==========================================================
      // RE-AUTHENTICATION
      // ==========================================================

      final AuthCredential credential =
          EmailAuthProvider.credential(
        email: email,
        password: currentPassword.trim(),
      );

      await user.reauthenticateWithCredential(
        credential,
      );

      // ==========================================================
      // UPDATE PASSWORD
      // ==========================================================

      await user.updatePassword(
        newPasswordTrim,
      );

      // ==========================================================
      // UPDATE SECURITY TIMESTAMP
      // ==========================================================

      await _firestore
          .collection("users")
          .doc(user.uid)
          .set(
        {
          "securityUpdatedAt":
              FieldValue.serverTimestamp(),

          "updatedAt":
              FieldValue.serverTimestamp(),
        },
        SetOptions(
          merge: true,
        ),
      );

      return null;
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case "wrong-password":
        case "invalid-credential":
          return "Kata sandi lama salah.";

        case "weak-password":
          return "Kata sandi baru terlalu lemah.";

        case "requires-recent-login":
          return "Sesi keamanan telah kedaluwarsa. Silakan login kembali.";

        case "user-disabled":
          return "Akun Anda dinonaktifkan.";

        case "network-request-failed":
          return "Koneksi internet terputus.";

        default:
          return e.message ??
              "Gagal mengubah kata sandi.";
      }
    } catch (_) {
      return "Terjadi kesalahan saat mengubah kata sandi.";
    }
  }


  // ===============================================================
  // LOGOUT
  // ===============================================================

  @override
  Future<void> logout() async {
    await HybridBackendService.unregisterCurrentDevice();
    await _auth.signOut();
  }


  // ===============================================================
  // PHONE AUTH
  // ===============================================================

  @override
  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    required Function(
      PhoneAuthCredential,
    ) verificationCompleted,
    required Function(
      FirebaseAuthException,
    ) verificationFailed,
    required Function(
      String,
      int?,
    ) codeSent,
    required Function(
      String,
    ) codeAutoRetrievalTimeout,
  }) async {
    String formattedPhone =
        phoneNumber
            .trim()
            .replaceAll(
              ' ',
              '',
            );

    if (formattedPhone.startsWith("0")) {
      formattedPhone =
          "+62${formattedPhone.substring(1)}";
    } else if (!formattedPhone.startsWith("+")) {
      if (formattedPhone.startsWith("62")) {
        formattedPhone =
            "+$formattedPhone";
      } else {
        formattedPhone =
            "+$formattedPhone";
      }
    }

    if (formattedPhone.length < 10) {
      throw FirebaseAuthException(
        code: "invalid-phone-number",
        message:
            "Nomor handphone tidak valid.",
      );
    }

    await _auth.verifyPhoneNumber(
      phoneNumber: formattedPhone,

      verificationCompleted:
          verificationCompleted,

      verificationFailed:
          verificationFailed,

      codeSent:
          codeSent,

      codeAutoRetrievalTimeout:
          codeAutoRetrievalTimeout,

      timeout:
          const Duration(
        seconds: 60,
      ),
    );
  }


  // ===============================================================
  // SIGN IN WITH PHONE OTP
  // ===============================================================

  @override
  Future<UserCredential?>
      signInWithPhoneNumber({
    required String verificationId,
    required String smsCode,
  }) async {
    final String code =
        smsCode.trim();

    if (verificationId.trim().isEmpty) {
      throw FirebaseAuthException(
        code: "invalid-verification-id",
        message:
            "Verification ID tidak valid.",
      );
    }

    if (code.isEmpty) {
      throw FirebaseAuthException(
        code: "invalid-verification-code",
        message:
            "Kode OTP wajib diisi.",
      );
    }

    final PhoneAuthCredential credential =
        PhoneAuthProvider.credential(
      verificationId:
          verificationId.trim(),
      smsCode: code,
    );

    return _auth.signInWithCredential(
      credential,
    );
  }
}
