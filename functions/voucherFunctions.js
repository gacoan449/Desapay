"use strict";

const crypto = require("crypto");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const admin = require("firebase-admin");
const {validateVoucher, normalizeVoucherCode} = require("./voucherEngine");

const db = admin.firestore();
const REGION = "asia-southeast2";
const MARKETING_ROLES = ["marketing", "super_admin"];

function requireMarketing(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Silakan login.");
  const token = request.auth.token || {};
  if (!MARKETING_ROLES.includes(token.adminRole)) {
    throw new HttpsError("permission-denied", "Akses khusus Marketing atau Super Admin.");
  }
  if (token.adminRole === "super_admin" &&
      (token.firebase || {}).sign_in_second_factor !== "totp") {
    throw new HttpsError("permission-denied", "Super Admin wajib memakai TOTP.");
  }
}

function cleanText(value, max = 120) {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

function claimDocumentId(code, uid, slot = 0) {
  return crypto.createHash("sha256").update(code + "\n" + uid + "\n" + slot, "utf8").digest("hex");
}

function toPublicVoucher(doc) {
  const data = doc.data() || {};
  return {
    code: doc.id,
    title: cleanText(data.title),
    description: cleanText(data.description, 500),
    discountType: data.discountType || "",
    value: Number.isSafeInteger(data.value) ? data.value : 0,
    maxDiscount: Number.isSafeInteger(data.maxDiscount) ? data.maxDiscount : null,
    minSubtotal: Number.isSafeInteger(data.minSubtotal) ? data.minSubtotal : 0,
    budget: Number.isSafeInteger(data.budget) ? data.budget : 0,
    startsAtMs: Number.isSafeInteger(data.startsAtMs) ? data.startsAtMs : 0,
    endsAtMs: Number.isSafeInteger(data.endsAtMs) ? data.endsAtMs : 0,
    status: data.status || "DRAFT",
    isActive: data.isActive === true,
    totalQuota: data.totalQuota || 0,
    perUserQuota: data.perUserQuota || 1,
    claimedCount: data.claimedCount || 0,
    usedCount: data.usedCount || 0,
    reservedCount: data.reservedCount || 0,
    reservedBudget: Number.isSafeInteger(data.reservedBudget) ? data.reservedBudget : 0,
    skus: Array.isArray(data.skus) ? data.skus : [],
    categories: Array.isArray(data.categories) ? data.categories : [],
    brands: Array.isArray(data.brands) ? data.brands : [],
    memberLevels: Array.isArray(data.memberLevels) ? data.memberLevels : [],
    requireKyc: data.requireKyc === true,
    kycRequirement: data.kycRequirement || (data.requireKyc === true ? "VERIFIED" : "ANY"),
    newUsersOnly: data.newUsersOnly === true,
    daysOfWeek: Array.isArray(data.daysOfWeek) ? data.daysOfWeek : [],
    startMinute: data.startMinute ?? null,
    endMinute: data.endMinute ?? null,
    cashbackCap: data.cashbackCap ?? null,
    discountIssued: Number.isSafeInteger(data.discountIssued) ? data.discountIssued : 0,
    cashbackIssued: Number.isSafeInteger(data.cashbackIssued) ? data.cashbackIssued : 0,
  };
}

exports.adminUpsertVoucher = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  requireMarketing(request);
  const input = request.data && request.data.voucher;
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new HttpsError("invalid-argument", "Data voucher tidak valid.");
  }
  let voucher;
  try {
    voucher = validateVoucher(input);
  } catch (error) {
    throw new HttpsError("invalid-argument", "Konfigurasi voucher tidak valid: " + error.message);
  }
  const title = cleanText(input.title, 120);
  if (!title) throw new HttpsError("invalid-argument", "Nama voucher wajib diisi.");
  const status = ["DRAFT", "SCHEDULED", "ACTIVE", "PAUSED", "COMPLETED", "ARCHIVED"].includes(voucher.status)
    ? voucher.status : "DRAFT";
  const ref = db.collection("vouchers").doc(voucher.code);
  const auditRef = db.collection("audit_logs").doc();
  await db.runTransaction(async (tx) => {
    const existing = await tx.get(ref);
    const previous = existing.exists ? existing.data() || {} : {};
    const claimedCount = Number.isSafeInteger(previous.claimedCount) ? previous.claimedCount : 0;
    const usedCount = Number.isSafeInteger(previous.usedCount) ? previous.usedCount : 0;
    const reservedCount = Number.isSafeInteger(previous.reservedCount) ? previous.reservedCount : 0;
    const reservedBudget = Number.isSafeInteger(previous.reservedBudget) ? previous.reservedBudget : 0;
    const promoCost = (Number.isSafeInteger(previous.discountIssued) ? previous.discountIssued : 0) +
      (Number.isSafeInteger(previous.cashbackIssued) ? previous.cashbackIssued : 0);
    if (voucher.budget > 0 && voucher.budget < promoCost + reservedBudget) {
      throw new HttpsError("failed-precondition", "Anggaran promo tidak boleh lebih kecil dari biaya yang sudah terpakai dan sedang direservasi.");
    }
    if (voucher.totalQuota < usedCount + reservedCount) {
      throw new HttpsError("failed-precondition", "Kuota tidak boleh lebih kecil dari voucher yang sudah dipakai atau sedang diproses.");
    }
    const effectiveStatus = usedCount >= voucher.totalQuota ? "EXHAUSTED" : status;
    const now = admin.firestore.FieldValue.serverTimestamp();
    tx.set(ref, {
      ...voucher,
      title,
      description: cleanText(input.description, 500),
      status: effectiveStatus,
      isActive: effectiveStatus === "ACTIVE",
      claimedCount,
      usedCount,
      reservedCount,
      reservedBudget,
      redeemedCount: Number.isSafeInteger(previous.redeemedCount) ? previous.redeemedCount : 0,
      createdAt: existing.exists ? previous.createdAt : now,
      createdBy: existing.exists ? previous.createdBy : request.auth.uid,
      updatedAt: now,
      updatedBy: request.auth.uid,
    }, {merge: true});
    tx.create(auditRef, {
      action: existing.exists ? "VOUCHER_UPDATED" : "VOUCHER_CREATED",
      actorUid: request.auth.uid,
      actorRole: request.auth.token.adminRole,
      resourceId: voucher.code,
      before: existing.exists ? {status: previous.status, totalQuota: previous.totalQuota} : null,
      after: {status, totalQuota: voucher.totalQuota, discountType: voucher.discountType},
      createdAt: now,
    });
  });
  return {success: true, code: voucher.code, status};
});

exports.adminGenerateVoucherCodes = onCall({region: REGION, timeoutSeconds: 120}, async (request) => {
  requireMarketing(request);
  const data = request.data || {};
  const template = data.template;
  const prefix = cleanText(data.prefix, 10).toUpperCase();
  const count = Number(data.count);
  if (!/^[A-Z0-9]{2,10}$/.test(prefix) || !Number.isSafeInteger(count) || count < 1 || count > 200 ||
      !template || typeof template !== "object" || Array.isArray(template)) {
    throw new HttpsError("invalid-argument", "Prefix, jumlah kode (1-200), atau template tidak valid.");
  }
  const title = cleanText(template.title, 120);
  if (!title) throw new HttpsError("invalid-argument", "Template harus memiliki nama voucher.");
  const status = ["DRAFT", "SCHEDULED", "ACTIVE"].includes(String(template.status || "DRAFT").toUpperCase())
    ? String(template.status || "DRAFT").toUpperCase() : "DRAFT";
  const codes = [];
  const refs = [];
  const seen = new Set();
  let attempts = 0;
  while (codes.length < count && attempts < count * 20) {
    attempts += 1;
    const code = prefix + crypto.randomBytes(4).toString("hex").toUpperCase();
    if (code.length > 24 || seen.has(code)) continue;
    const ref = db.collection("vouchers").doc(code);
    const exists = await ref.get();
    if (exists.exists) continue;
    const candidate = {...template, code, title, status};
    let normalized;
    try {
      normalized = validateVoucher(candidate);
    } catch (error) {
      throw new HttpsError("invalid-argument", "Template voucher tidak valid: " + error.message);
    }
    seen.add(code);
    codes.push(code);
    refs.push({ref, normalized});
  }
  if (codes.length !== count) {
    throw new HttpsError("aborted", "Gagal membuat semua kode unik. Coba lagi.");
  }
  const batch = db.batch();
  for (const entry of refs) {
    batch.create(entry.ref, {
      ...entry.normalized,
      title,
      description: cleanText(template.description, 500),
      status,
      isActive: status === "ACTIVE",
      claimedCount: 0,
      usedCount: 0,
      reservedCount: 0,
      reservedBudget: 0,
      redeemedCount: 0,
      cashbackIssued: 0,
      discountIssued: 0,
      createdBy: request.auth.uid,
      updatedBy: request.auth.uid,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }
  const auditRef = db.collection("audit_logs").doc();
  batch.create(auditRef, {
    action: "VOUCHER_CODES_GENERATED",
    actorUid: request.auth.uid,
    actorRole: request.auth.token.adminRole,
    resourceId: prefix,
    after: {prefix, count, status},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();
  return {success: true, prefix, count: codes.length, codes};
});

exports.adminListVouchers = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  requireMarketing(request);
  const snapshot = await db.collection("vouchers").orderBy("updatedAt", "desc").limit(500).get();
  return {items: snapshot.docs.map(toPublicVoucher)};
});

exports.adminGetVoucherReport = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  requireMarketing(request);
  const snapshot = await db.collection("vouchers").limit(500).get();
  const report = snapshot.docs.reduce((sum, doc) => {
    const data = doc.data() || {};
    sum.vouchers += 1;
    sum.claimed += Number.isSafeInteger(data.claimedCount) ? data.claimedCount : 0;
    sum.redeemed += Number.isSafeInteger(data.redeemedCount) ? data.redeemedCount : 0;
    sum.cashbackIssued += Number.isSafeInteger(data.cashbackIssued) ? data.cashbackIssued : 0;
    sum.discountIssued += Number.isSafeInteger(data.discountIssued) ? data.discountIssued : 0;
    const budget = Number.isSafeInteger(data.budget) ? data.budget : 0;
    const reserved = Number.isSafeInteger(data.reservedBudget) ? data.reservedBudget : 0;
    const spent = (Number.isSafeInteger(data.discountIssued) ? data.discountIssued : 0) +
      (Number.isSafeInteger(data.cashbackIssued) ? data.cashbackIssued : 0);
    if (budget > 0) {
      sum.budget += budget;
      sum.budgetRemaining += Math.max(0, budget - spent - reserved);
      sum.budgetOverrun += Math.max(0, spent + reserved - budget);
    } else {
      sum.unlimitedBudgetVouchers += 1;
    }
    sum.reservedBudget += reserved;
    return sum;
  }, {vouchers: 0, claimed: 0, redeemed: 0, cashbackIssued: 0, discountIssued: 0,
    budget: 0, budgetRemaining: 0, budgetOverrun: 0, unlimitedBudgetVouchers: 0, reservedBudget: 0});
  report.totalPromoCost = report.cashbackIssued + report.discountIssued;
  report.budgetReserved = report.reservedBudget;
  return report;
});

exports.claimVoucher = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  if (!request.auth || !request.auth.uid) throw new HttpsError("unauthenticated", "Silakan login.");
  if (request.auth.token.email_verified !== true) {
    throw new HttpsError("failed-precondition", "Verifikasi email Anda terlebih dahulu sebelum mengklaim voucher.");
  }
  const uid = request.auth.uid;
  let code;
  try {
    code = normalizeVoucherCode(request.data && request.data.code);
  } catch (_) {
    throw new HttpsError("invalid-argument", "Kode voucher tidak valid.");
  }
  const dayKey = new Intl.DateTimeFormat("en-CA", {timeZone: "Asia/Jakarta", year: "numeric", month: "2-digit", day: "2-digit"}).format(new Date());
  const limitId = crypto.createHash("sha256").update(uid + "\\n" + dayKey, "utf8").digest("hex");
  const limitRef = db.collection("voucher_claim_limits").doc(limitId);
  const deviceKey = cleanText(request.data && request.data.deviceKey, 64).toLowerCase();
  if (!/^[a-f0-9]{64}$/.test(deviceKey)) {
    throw new HttpsError("invalid-argument", "Identitas instalasi aplikasi tidak valid. Perbarui aplikasi lalu coba lagi.");
  }
  const deviceLimitId = crypto.createHash("sha256")
    .update(deviceKey + "\\n" + dayKey, "utf8").digest("hex");
  const deviceLimitRef = db.collection("voucher_device_claim_limits").doc(deviceLimitId);
  await db.runTransaction(async (tx) => {
    const [limitSnap, deviceLimitSnap] = await Promise.all([tx.get(limitRef), tx.get(deviceLimitRef)]);
    const dailyLimit = limitSnap.exists ? (limitSnap.data() || {}) : {};
    const deviceLimit = deviceLimitSnap.exists ? (deviceLimitSnap.data() || {}) : {};
    const attempts = Number.isSafeInteger(dailyLimit.attempts) ? dailyLimit.attempts : 0;
    const deviceAttempts = Number.isSafeInteger(deviceLimit.attempts) ? deviceLimit.attempts : 0;
    if (attempts >= 30) throw new HttpsError("resource-exhausted", "Batas percobaan kode voucher harian akun tercapai.");
    if (deviceAttempts >= 20) throw new HttpsError("resource-exhausted", "Batas percobaan kode voucher harian perangkat tercapai.");
    const now = admin.firestore.FieldValue.serverTimestamp();
    tx.set(limitRef, {uid, dayKey, attempts: attempts + 1, updatedAt: now}, {merge: true});
    tx.set(deviceLimitRef, {deviceHash: deviceLimitId, dayKey, attempts: deviceAttempts + 1, updatedAt: now}, {merge: true});
  });
  const voucherRef = db.collection("vouchers").doc(code);
  const userRef = db.collection("users").doc(uid);
  const userClaimsQuery = db.collection("voucher_claims")
    .where("uid", "==", uid).where("voucherCode", "==", code);
  return db.runTransaction(async (tx) => {
    const [voucherSnap, userSnap, claimsSnap] = await Promise.all([
      tx.get(voucherRef), tx.get(userRef), tx.get(userClaimsQuery),
    ]);
    if (!voucherSnap.exists || !userSnap.exists) throw new HttpsError("not-found", "Voucher atau akun tidak ditemukan.");
    const voucher = voucherSnap.data() || {};
    const user = userSnap.data() || {};
    const claims = claimsSnap.docs;
    const reusable = claims.find((doc) => ["CLAIMED", "RESERVED"].includes((doc.data() || {}).status));
    if (reusable) {
      return {success: true, reused: true, claimId: reusable.id, status: (reusable.data() || {}).status};
    }
    const nowMs = Date.now();
    const startsAt = Number.isSafeInteger(voucher.startsAtMs) ? voucher.startsAtMs : 0;
    const endsAt = Number.isSafeInteger(voucher.endsAtMs) ? voucher.endsAtMs : 0;
    const claimedCount = Number.isSafeInteger(voucher.claimedCount) ? voucher.claimedCount : 0;
    const usedCount = Number.isSafeInteger(voucher.usedCount) ? voucher.usedCount : 0;
    const totalQuota = Number.isSafeInteger(voucher.totalQuota) ? voucher.totalQuota : 0;
    const perUserQuota = Number.isSafeInteger(voucher.perUserQuota) ? voucher.perUserQuota : 1;
    const consumedUserClaims = claims.filter((doc) =>
      ["CLAIMED", "RESERVED", "REDEEMED"].includes((doc.data() || {}).status)).length;
    if (consumedUserClaims >= perUserQuota) {
      throw new HttpsError("failed-precondition", "Batas klaim voucher per akun sudah tercapai.");
    }
    if (voucher.isActive !== true || voucher.status !== "ACTIVE" ||
        (startsAt && nowMs < startsAt) || (endsAt && nowMs >= endsAt) ||
        totalQuota < 1 || usedCount >= totalQuota) {
      throw new HttpsError("failed-precondition", "Voucher tidak aktif atau kuota habis.");
    }
    if (user.role !== "user" || user.disabled === true || user.isBlocked === true) {
      throw new HttpsError("permission-denied", "Akun tidak memenuhi syarat klaim.");
    }
    const claimRef = db.collection("voucher_claims")
      .doc(claimDocumentId(code, uid, claims.length));
    const now = admin.firestore.FieldValue.serverTimestamp();
    tx.update(voucherRef, {
      claimedCount: claimedCount + 1,
      updatedAt: now,
    });
    tx.create(claimRef, {
      claimId: claimRef.id, voucherCode: code, uid, status: "CLAIMED",
      claimedAt: now, updatedAt: now,
    });
    return {success: true, claimId: claimRef.id, status: "CLAIMED"};
  });
});

exports.listMyVouchers = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  if (!request.auth || !request.auth.uid) throw new HttpsError("unauthenticated", "Silakan login.");
  const snapshot = await db.collection("voucher_claims")
    .where("uid", "==", request.auth.uid)
    .orderBy("claimedAt", "desc").limit(100).get();
  const items = [];
  for (const claimDoc of snapshot.docs) {
    const claim = claimDoc.data() || {};
    const voucherSnap = await db.collection("vouchers").doc(String(claim.voucherCode || "")).get();
    if (!voucherSnap.exists) continue;
    const voucher = toPublicVoucher(voucherSnap);
    items.push({
      claimId: claimDoc.id, status: claim.status || "CLAIMED",
      claimedAtMs: claim.claimedAt && typeof claim.claimedAt.toMillis === "function" ? claim.claimedAt.toMillis() : null,
      voucher,
    });
  }
  return {items};
});


exports.refreshVoucherLifecycle = onSchedule(
  {schedule: "every 15 minutes", region: REGION, timeZone: "Asia/Jakarta", timeoutSeconds: 120, memory: "256MiB"},
  async () => {
    const now = Date.now();
    const snapshot = await db.collection("vouchers").limit(500).get();
    const batch = db.batch();
    let writes = 0;
    const completedVoucherCodes = [];
    for (const doc of snapshot.docs) {
      const voucher = doc.data() || {};
      const status = String(voucher.status || "DRAFT").toUpperCase();
      const startsAt = Number.isSafeInteger(voucher.startsAtMs) ? voucher.startsAtMs : 0;
      const endsAt = Number.isSafeInteger(voucher.endsAtMs) ? voucher.endsAtMs : 0;
      const used = Number.isSafeInteger(voucher.usedCount) ? voucher.usedCount : 0;
      const quota = Number.isSafeInteger(voucher.totalQuota) ? voucher.totalQuota : 0;
      let nextStatus = status;
      if (["ACTIVE", "SCHEDULED"].includes(status) && endsAt && now >= endsAt) {
        nextStatus = "COMPLETED";
      } else if (["ACTIVE", "SCHEDULED", "EXHAUSTED"].includes(status) && quota > 0 && used >= quota) {
        nextStatus = "EXHAUSTED";
      } else if (status === "EXHAUSTED" && quota > used && (!endsAt || now < endsAt)) {
        nextStatus = "ACTIVE";
      } else if (status === "SCHEDULED" && (!startsAt || now >= startsAt)) {
        nextStatus = "ACTIVE";
      }
      if (nextStatus === "COMPLETED" && status !== "COMPLETED") {
        completedVoucherCodes.push(doc.id);
      }
      if (nextStatus !== status || (voucher.isActive === true) !== (nextStatus === "ACTIVE")) {
        batch.update(doc.ref, {
          status: nextStatus,
          isActive: nextStatus === "ACTIVE",
          lifecycleUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        writes += 1;
      }
    }
    if (writes) await batch.commit();
    for (const voucherCode of completedVoucherCodes) {
      let cursor = null;
      while (true) {
        let claimsQuery = db.collection("voucher_claims")
          .where("voucherCode", "==", voucherCode).limit(400);
        if (cursor) claimsQuery = claimsQuery.startAfter(cursor);
        const claims = await claimsQuery.get();
        if (claims.empty) break;
        const claimBatch = db.batch();
        let claimWrites = 0;
        for (const claimDoc of claims.docs) {
          if ((claimDoc.data() || {}).status !== "CLAIMED") continue;
          claimBatch.update(claimDoc.ref, {
            status: "EXPIRED",
            expiredAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          claimWrites += 1;
        }
        if (claimWrites) await claimBatch.commit();
        cursor = claims.docs[claims.docs.length - 1];
        if (claims.size < 400) break;
      }
    }
    const cutoffDay = new Intl.DateTimeFormat("en-CA", {
      timeZone: "Asia/Jakarta", year: "numeric", month: "2-digit", day: "2-digit",
    }).format(new Date(now - 35 * 24 * 60 * 60 * 1000));
    for (const collectionName of ["voucher_claim_limits", "voucher_device_claim_limits"]) {
      const expired = await db.collection(collectionName)
        .where("dayKey", "<", cutoffDay).limit(400).get();
      if (!expired.empty) {
        const cleanup = db.batch();
        expired.docs.forEach((doc) => cleanup.delete(doc.ref));
        await cleanup.commit();
      }
    }
  },
);
