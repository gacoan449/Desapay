"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const admin = require("firebase-admin");

const db = admin.firestore();
const ROLE_VALUES = new Set(["super_admin", "finance", "cs", "marketing", "ops", "user"]);
const ALLOWED_ROLES = ROLE_VALUES;

function requireSuperAdmin(request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Admin harus login.");
  }
  const token = request.auth.token || {};
  const firebase = token.firebase || {};
  if (token.adminRole !== "super_admin" ||
      typeof firebase.sign_in_second_factor !== "string" ||
      !firebase.sign_in_second_factor) {
    throw new HttpsError(
      "permission-denied",
      "Aksi ini hanya untuk Super Admin dengan MFA aktif.",
    );
  }
}

exports.adminSetRole = onCall({region: "asia-southeast2", timeoutSeconds: 30}, async (request) => {
  requireSuperAdmin(request);
  const uid = typeof request.data?.uid === "string" ? request.data.uid.trim() : "";
  const role = typeof request.data?.role === "string" ? request.data.role.trim() : "";
  if (!uid || uid.length > 128 || uid === request.auth.uid ||
      !ALLOWED_ROLES.has(role)) {
    throw new HttpsError("invalid-argument", "UID atau role target tidak valid.");
  }

  const userRef = db.collection("users").doc(uid);
  const auditRef = db.collection("audit_logs").doc();
  let target;
  try {
    target = await admin.auth().getUser(uid);
  } catch (_) {
    throw new HttpsError("not-found", "Akun Firebase Authentication tidak ditemukan.");
  }
  const profile = await userRef.get();
  if (!profile.exists) {
    throw new HttpsError("not-found", "Profil pengguna DesaPay tidak ditemukan.");
  }

  const previousClaims = target.customClaims || {};
  const previousRole = typeof previousClaims.adminRole === "string"
    ? previousClaims.adminRole
    : "user";
  const nextClaims = {...previousClaims};
  if (role === "user") {
    delete nextClaims.adminRole;
    delete nextClaims.admin;
  } else {
    nextClaims.adminRole = role;
    nextClaims.admin = true;
  }

  await auditRef.set({
    action: "ADMIN_ROLE_CHANGE",
    actorUid: request.auth.uid,
    actorRole: "super_admin",
    targetUid: uid,
    previousRole,
    nextRole: role,
    status: "PENDING",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  let claimsChanged = false;
  try {
    await admin.auth().setCustomUserClaims(uid, nextClaims);
    claimsChanged = true;
    await userRef.set({
      role: role === "user" ? "user" : "admin",
      adminRole: role === "user" ? admin.firestore.FieldValue.delete() : role,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, {merge: true});
    await auditRef.update({
      status: "SUCCESS",
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return {success: true, uid, role};
  } catch (error) {
    if (claimsChanged) {
      try {
        await admin.auth().setCustomUserClaims(uid, previousClaims);
      } catch (rollbackError) {
        await auditRef.update({
          status: "MANUAL_REVIEW",
          errorCode: "CLAIMS_ROLLBACK_FAILED",
        });
        throw new HttpsError(
          "internal",
          "Perubahan role gagal dan rollback claims perlu pemeriksaan manual.",
        );
      }
    }
    await auditRef.update({
      status: "FAILED",
      errorCode: "ROLE_UPDATE_FAILED",
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    throw new HttpsError("internal", "Gagal memperbarui peran admin.");
  }
});
