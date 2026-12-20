"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onDocumentWrittenWithAuthContext} = require("firebase-functions/v2/firestore");
const admin = require("firebase-admin");
const functions = require("firebase-functions/v1");
const {withSupabaseAuthenticatedRole} = require("./scripts/supabase_role_claims");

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
      firebase.sign_in_second_factor !== "totp") {
    throw new HttpsError(
      "permission-denied",
      "Aksi ini hanya untuk Super Admin dengan MFA aktif.",
    );
  }
}


async function requireAdminRole(request, allowedRoles) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Admin harus login.");
  }
  const token = request.auth.token || {};
  const role = token.adminRole;
  if (!allowedRoles.includes(role)) {
    throw new HttpsError("permission-denied", "Role tidak memiliki akses.");
  }
  if (role === "super_admin") {
    const firebase = token.firebase || {};
    if (typeof firebase.sign_in_second_factor !== "string" ||
        !firebase.sign_in_second_factor) {
      throw new HttpsError("permission-denied", "Super Admin wajib menggunakan MFA.");
    }
  }
}

exports.belanjakuListCourierCandidates = onCall(
  {region: "asia-southeast2", timeoutSeconds: 30},
  async (request) => {
    await requireAdminRole(request, ["ops", "super_admin"]);
    const [users, couriers, areaSnapshot] = await Promise.all([
      db.collection("users").where("role", "==", "user").limit(50).get(),
      db.collection("users").where("role", "==", "courier").limit(50).get(),
      db.collection("belanjaku_delivery_areas").limit(100).get(),
    ]);

    const mapUser = (doc) => {
      const data = doc.data() || {};
      return {
        uid: doc.id,
        name: String(data.nama || data.name || data.displayName || "Pengguna"),
        email: String(data.email || ""),
        phone: String(data.phone || data.telepon || ""),
        role: data.role === "courier" ? "courier" : "user",
        isActive: data.isActive !== false,
        serviceAreaIds: Array.isArray(data.serviceAreaIds) ? data.serviceAreaIds : [],
      };
    };
    const areas = areaSnapshot.docs
      .filter((doc) => doc.data().isActive !== false)
      .map((doc) => ({
        id: doc.id,
        name: String(doc.data().name || doc.data().nama || doc.data().title || doc.id),
      }));
    return {
      users: users.docs.map(mapUser),
      couriers: couriers.docs.map(mapUser),
      areas,
    };
  }
);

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
  const nextClaims = withSupabaseAuthenticatedRole(previousClaims);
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
      role: role === "user" ? "user" : (role === "super_admin" ? "admin" : role),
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



exports.adminListAuditLogs = onCall(
  {region: "asia-southeast2", timeoutSeconds: 30},
  async (request) => {
    requireSuperAdmin(request);
    const cursor = request.data && request.data.cursor;
    let query = db.collection("audit_logs")
      .orderBy("createdAt", "desc")
      .orderBy(admin.firestore.FieldPath.documentId(), "desc");
    if (cursor !== null && cursor !== undefined) {
      const createdAtMs = Number(cursor.createdAtMs);
      const id = typeof cursor.id === "string" ? cursor.id : "";
      if (!Number.isFinite(createdAtMs) || !id || id.length > 1500) {
        throw new HttpsError("invalid-argument", "Cursor audit log tidak valid.");
      }
      query = query.startAfter(
        admin.firestore.Timestamp.fromMillis(createdAtMs),
        id,
      );
    }
    const snapshot = await query.limit(26).get();
    const page = snapshot.docs.slice(0, 25);
    const items = page.map((doc) => {
      const data = doc.data() || {};
      const createdAt = data.createdAt;
      return {
        id: doc.id,
        action: data.action || "ADMIN_ACTION",
        actorUid: data.actorUid || "",
        actorRole: data.actorRole || "",
        targetUid: data.targetUid || "",
        resourceId: data.resourceId || "",
        resourcePath: data.resourcePath || "",
        status: data.status || "",
        amount: typeof data.amount === "number" ? data.amount : null,
        reason: data.reason || "",
        previousRole: data.previousRole || "",
        nextRole: data.nextRole || "",
        before: sanitizeAuditValue(data.before),
        after: sanitizeAuditValue(data.after),
        createdAtMs: createdAt && typeof createdAt.toMillis === "function"
          ? createdAt.toMillis()
          : null,
      };
    });
    const last = page.length ? page[page.length - 1] : null;
    const nextCursor = snapshot.docs.length > 25 && last && last.createdAtMs
      ? {createdAtMs: last.createdAtMs, id: last.id}
      : null;
    return {items, nextCursor};
  }
);

// Admin client-side writes are audited from Firestore auth-context events.
// Server-side callable mutations write their own audit event transactionally.
function sanitizeAuditValue(value, depth = 0) {
  if (value === null || value === undefined) return value;
  if (depth > 4) return "[TRUNCATED]";
  if (typeof value === "string") return value.length > 500 ? value.slice(0, 500) : value;
  if (typeof value === "number" || typeof value === "boolean") return value;
  if (value instanceof Date) return value.toISOString();
  if (value && typeof value.toDate === "function") return value.toDate().toISOString();
  if (Array.isArray(value)) return value.slice(0, 20).map((item) => sanitizeAuditValue(item, depth + 1));
  if (typeof value === "object") {
    const output = {};
    for (const [key, child] of Object.entries(value).slice(0, 80)) {
      if (/password|pin|token|secret|apikey|api_key|ktp|selfie|photo|image|file|credential/i.test(key)) {
        output[key] = "[REDACTED]";
      } else {
        output[key] = sanitizeAuditValue(child, depth + 1);
      }
    }
    return output;
  }
  return String(value);
}

async function auditAdminFirestoreWrite(event) {
  const actorUid = event.authId;
  if (!actorUid) return;

  let actor;
  try {
    actor = await admin.auth().getUser(actorUid);
  } catch (_) {
    // Ignore service accounts, API keys, and identities that are not Firebase users.
    return;
  }
  const actorRole = actor.customClaims && actor.customClaims.adminRole;
  if (!["super_admin", "finance", "cs", "marketing", "ops"].includes(actorRole)) return;

  const change = event.data;
  if (!change) return;
  const before = change.before && change.before.exists ? change.before.data() : null;
  const after = change.after && change.after.exists ? change.after.data() : null;
  const resourcePath = (change.after && change.after.ref.path) ||
    (change.before && change.before.ref.path) || event.document || "unknown";

  const auditRef = event.id
    ? db.collection("audit_logs").doc(event.id)
    : db.collection("audit_logs").doc();
  await auditRef.set({
    action: "ADMIN_FIRESTORE_WRITE",
    actorUid,
    actorRole,
    resourcePath,
    before: sanitizeAuditValue(before),
    after: sanitizeAuditValue(after),
    authType: event.authType || "unknown",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
}

const auditedAdminPaths = [
  "users/{uid}",
  "keluhan_pelanggan/{ticketId}",
  "products/{productId}",
  "promos/{promoId}",
  "announcements/{announcementId}",
  "banners/{bannerId}",
  "home_menus/{menuId}",
  "app_config/theme",
  "app_config/home_layout",
  "settings/{settingId}",
  "devices/{deviceId}",
  "bank_mutations/{mutationId}",
  "belanjaku_products/{productId}",
  "belanjaku_delivery_areas/{areaId}",
  "belanjaku_vouchers/{voucherCode}",
];

auditedAdminPaths.forEach((documentPath, index) => {
  exports[`auditAdminFirestoreWrite${index + 1}`] =
    onDocumentWrittenWithAuthContext(
      {document: documentPath, region: "asia-southeast2", retry: true},
      auditAdminFirestoreWrite,
    );
});


// Firebase ID tokens used by Supabase Data API must carry the Postgres role.
// This claim grants only the authenticated database role; RLS still decides access.
exports.provisionSupabaseAuthenticatedRole = functions.auth.user().onCreate(async (user) => {
  const authUser = await admin.auth().getUser(user.uid);
  const existing = authUser.customClaims || {};
  if (existing.role === "authenticated") return null;
  await admin.auth().setCustomUserClaims(
    user.uid,
    withSupabaseAuthenticatedRole(existing),
  );
  return null;
});
