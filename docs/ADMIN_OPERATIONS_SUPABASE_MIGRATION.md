# Migrasi Admin Operations ke Supabase

Tanggal: 2026-12-22  
PR: #57 — `migration/admin-cs-supabase`

## Scope yang dipindahkan

| Firebase callable | Supabase action | Akses |
|---|---|---|
| `belanjakuListCourierCandidates` | `courier_candidates` | Ops / Super Admin; Super Admin wajib TOTP |
| `adminListAuditLogs` | `audit_logs` | Super Admin + TOTP |
| `adminSetRole` | `set_role` | Super Admin + TOTP |

Portal Admin memanggil ketiga action melalui `AdminOperationsBackendService` dan Edge Function `admin-operations`.

## Otorisasi dan perubahan custom claims

- Firebase ID token diverifikasi RS256, issuer, audience, waktu, dan subject oleh helper bersama.
- Role aktor dicek ulang dari Firebase Identity Platform `projects.accounts:lookup`; token lama dengan role yang sudah dicabut ditolak.
- Super Admin harus menyertakan bukti MFA TOTP pada token.
- Perubahan role memakai Identity Platform `projects.accounts:update` dengan `customAttributes`, melalui OAuth service account di server.
- Klaim lain dipertahankan, `role=authenticated` tetap ada untuk Supabase RLS, dan hanya `adminRole/admin` yang dihapus saat demosi ke `user`.
- Aksi role menulis audit PENDING, memperbarui claims, memperbarui profil Firestore dengan update-time precondition, lalu menulis SUCCESS. Jika update profil gagal, claims dipulihkan. Jika rollback claims gagal, audit menjadi MANUAL_REVIEW.
- Service account membutuhkan izin Identity Platform `firebaseauth.users.get` dan `firebaseauth.users.update`, selain akses Firestore yang dibutuhkan. Nilai credential hanya boleh dipasang sebagai Supabase secret; tidak pernah dimasukkan ke repository atau APK.

## Pagination dan audit

Audit log menggunakan urutan `createdAt DESC, __name__ DESC`, halaman 25 item, dan cursor dua nilai (timestamp + document reference). Nilai audit disanitasi; field yang mengandung password, PIN, token, secret, API key, KTP, selfie, foto, atau credential direduksi.

## Batas

- `adminCsReplyComplaint`, `adminCsUpdateComplaint`, `adminCsComplaintReport`, dan `adminCsGetComplaintContext` sudah diarahkan oleh halaman CS ke Edge Function `admin-cs` sebelumnya.
- `adminCsRequestRefund` dan `adminCsRecheckDigiflazzStatus` tidak diubah dalam PR ini. Keduanya tetap masuk batch transaksi/provider yang memerlukan pengujian idempotensi dan status provider.
- `belanjakuAdminSetCourierRole` dan `adminListProducts` tidak termasuk dalam 3 callable inventory ini dan tidak diubah.
- Tidak ada perubahan saldo/ledger, PIN, TriPay, transaksi provider, MFA/bootstrap, atau data produksi.
- Tidak ada deploy atau pemanggilan Identity Platform/Firestore produksi dari CI. Staging test dengan service account berizin tetap wajib sebelum merge/deploy.
