"use strict";

// Run only from a trusted workstation with Firebase Admin SDK credentials.
// Example:
// GOOGLE_APPLICATION_CREDENTIALS=/secure/service-account.json node functions/scripts/bootstrap-super-admin.js FIREBASE_AUTH_UID

const admin = require("firebase-admin");
const {withSupabaseAuthenticatedRole} = require("./supabase_role_claims");

async function main() {
  const uid = process.argv[2];
  const approvedUid = process.env.DESAPAY_BOOTSTRAP_SUPER_ADMIN_UID;
  const confirmation = process.env.DESAPAY_CONFIRM_SUPER_ADMIN_BOOTSTRAP;
  const expectedProject = process.env.DESAPAY_FIREBASE_PROJECT_ID;
  if (!uid || uid.length > 128 ||
      !approvedUid || uid !== approvedUid ||
      confirmation !== "I_CONFIRM_SUPER_ADMIN_BOOTSTRAP" ||
      !expectedProject) {
    throw new Error(
        "Set DESAPAY_BOOTSTRAP_SUPER_ADMIN_UID, " +
        "DESAPAY_CONFIRM_SUPER_ADMIN_BOOTSTRAP=I_CONFIRM_SUPER_ADMIN_BOOTSTRAP, " +
        "DESAPAY_FIREBASE_PROJECT_ID, then pass the same UID.",
    );
  }
  admin.initializeApp({
    credential: admin.credential.applicationDefault(),
    projectId: expectedProject,
  });
  if (admin.app().options.projectId !== expectedProject) {
    throw new Error("Firebase project tidak cocok dengan DESAPAY_FIREBASE_PROJECT_ID.");
  }
  const user = await admin.auth().getUser(uid);
  const profile = await admin.firestore().collection("users").doc(uid).get();
  if (!profile.exists) throw new Error("Profil users/{uid} tidak ditemukan.");
  const existing = user.customClaims || {};
  await admin.auth().setCustomUserClaims(uid, withSupabaseAuthenticatedRole({
    ...existing,
    admin: true,
    adminRole: "super_admin",
  }));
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
