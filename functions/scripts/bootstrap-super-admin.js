"use strict";

// Run only from a trusted workstation with Firebase Admin SDK credentials.
// Example:
// GOOGLE_APPLICATION_CREDENTIALS=/secure/service-account.json \//   node functions/scripts/bootstrap-super-admin.js FIREBASE_AUTH_UID

const admin = require("firebase-admin");

async function main() {
  const uid = process.argv[2];
  if (!uid || uid.length > 128) {
    throw new Error("Usage: node functions/scripts/bootstrap-super-admin.js <AUTH_UID>");
  }
  admin.initializeApp({credential: admin.credential.applicationDefault()});
  const user = await admin.auth().getUser(uid);
  const profile = await admin.firestore().collection("users").doc(uid).get();
  if (!profile.exists) throw new Error("Profil users/{uid} tidak ditemukan.");
  const existing = user.customClaims || {};
  await admin.auth().setCustomUserClaims(uid, {
    ...existing,
    admin: true,
    adminRole: "super_admin",
  });
  await admin.firestore().collection("users").doc(uid).set({
    role: "admin",
    adminRole: "super_admin",
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, {merge: true});
  process.stdout.write("Super Admin claim berhasil dipasang. Logout lalu login kembali dan aktifkan MFA.\n");
  await admin.app().delete();
}

main().catch((error) => {
  process.stderr.write(String(error.message || error) + "\n");
  process.exitCode = 1;
});
