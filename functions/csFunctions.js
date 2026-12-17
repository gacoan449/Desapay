"use strict";

const crypto = require("crypto");
const {defineSecret} = require("firebase-functions/params");
const admin = require("firebase-admin");
const {onCall, HttpsError} = require("firebase-functions/v2/https");

const db = admin.firestore();
const REGION = "asia-southeast2";
const DIGIFLAZZ_USERNAME = defineSecret("DIGIFLAZZ_USERNAME");
const DIGIFLAZZ_API_KEY = defineSecret("DIGIFLAZZ_API_KEY");
const STATUSES = new Set(["Pending", "Diproses", "Selesai", "Ditolak"]);
const PRIORITIES = new Set(["Rendah", "Normal", "Tinggi", "Urgent"]);

function requireCs(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Silakan login.");
  const token = request.auth.token || {};
  const role = token.adminRole;
  if (!["cs", "super_admin"].includes(role)) {
    throw new HttpsError("permission-denied", "Akses khusus Customer Service.");
  }
  if (role === "super_admin" &&
      (!token.firebase || token.firebase.sign_in_second_factor !== "totp")) {
    throw new HttpsError("permission-denied", "Super Admin wajib memakai MFA TOTP.");
  }
  return role;
}

function cleanText(value, max, required = false) {
  const result = typeof value === "string" ? value.trim() : "";
  if ((required && !result) || result.length > max) {
    throw new HttpsError("invalid-argument", "Isi teks tidak valid.");
  }
  return result;
}

exports.adminCsReplyComplaint = onCall(
    {region: REGION, timeoutSeconds: 30},
    async (request) => {
      const role = requireCs(request);
      const ticketId = cleanText(request.data && request.data.ticketId, 150, true);
      const message = cleanText(request.data && request.data.message, 2000, true);
      const nextStatus = request.data && request.data.status;
      if (nextStatus !== undefined && !STATUSES.has(nextStatus)) {
        throw new HttpsError("invalid-argument", "Status keluhan tidak valid.");
      }
      const ticketRef = db.collection("keluhan_pelanggan").doc(ticketId);
      const replyRef = ticketRef.collection("percakapan").doc();
      const auditRef = db.collection("audit_logs").doc();
      await db.runTransaction(async (tx) => {
        const ticket = await tx.get(ticketRef);
        if (!ticket.exists) throw new HttpsError("not-found", "Keluhan tidak ditemukan.");
        const data = ticket.data() || {};
        if (typeof data.uid !== "string" || !data.uid) {
          throw new HttpsError("failed-precondition", "Keluhan tidak memiliki pemilik yang sah.");
        }
        const now = admin.firestore.FieldValue.serverTimestamp();
        tx.create(replyRef, {
          senderUid: request.auth.uid,
          senderRole: role,
          message,
          createdAt: now,
          visibility: "public",
        });
        const patch = {
          ...(data.firstReplyAt ? {} : {firstReplyAt: now}),
          lastReply: message,
          lastReplyAt: now,
          lastRepliedBy: request.auth.uid,
          updatedAt: now,
          status: nextStatus || (data.status === "Pending" ? "Diproses" : data.status),
        };
        tx.update(ticketRef, patch);
        const notificationRef = db.collection("notifikasi").doc();
        tx.create(notificationRef, {
          uid: data.uid,
          tipe: "keluhan",
          judul: "Balasan Customer Service",
          pesan: "Ada balasan baru untuk keluhan Anda.",
          status: "baru",
          ticketId,
          timestamp: now,
        });
        tx.create(auditRef, {
          action: "CS_COMPLAINT_REPLY",
          actorUid: request.auth.uid,
          actorRole: role,
          resourcePath: ticketRef.path,
          status: "SUCCESS",
          createdAt: now,
        });
      });
      return {success: true, replyId: replyRef.id};
    },
);

exports.adminCsUpdateComplaint = onCall(
    {region: REGION, timeoutSeconds: 30},
    async (request) => {
      const role = requireCs(request);
      const ticketId = cleanText(request.data && request.data.ticketId, 150, true);
      const status = request.data && request.data.status;
      const priority = request.data && request.data.priority;
      const assigneeUid = request.data && request.data.assigneeUid;
      const internalNote = request.data && request.data.internalNote;
      if (status !== undefined && !STATUSES.has(status)) {
        throw new HttpsError("invalid-argument", "Status keluhan tidak valid.");
      }
      if (priority !== undefined && !PRIORITIES.has(priority)) {
        throw new HttpsError("invalid-argument", "Prioritas tidak valid.");
      }
      const patch = {updatedAt: admin.firestore.FieldValue.serverTimestamp()};
      if (status !== undefined) patch.status = status;
      if (priority !== undefined) patch.priority = priority;
      if (assigneeUid !== undefined) patch.assigneeUid = cleanText(assigneeUid, 128);
      const noteText = internalNote !== undefined ? cleanText(internalNote, 2000, true) : null;
      const ref = db.collection("keluhan_pelanggan").doc(ticketId);
      const noteRef = noteText ? ref.collection("catatan_internal").doc() : null;
      const auditRef = db.collection("audit_logs").doc();
      await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) throw new HttpsError("not-found", "Keluhan tidak ditemukan.");
        tx.update(ref, patch);
        if (noteRef) tx.create(noteRef, {
          note: noteText,
          createdBy: request.auth.uid,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.create(auditRef, {
          action: "CS_COMPLAINT_UPDATE",
          actorUid: request.auth.uid,
          actorRole: role,
          resourcePath: ref.path,
          status: "SUCCESS",
          changes: Object.keys(patch),
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      });
      return {success: true};
    },
);

exports.adminCsComplaintReport = onCall(
    {region: REGION, timeoutSeconds: 30},
    async (request) => {
      requireCs(request);
      const snap = await db.collection("keluhan_pelanggan")
          .orderBy("waktuMasuk", "desc").limit(500).get();
      const categories = {};
      let completed = 0;
      let responseTotal = 0;
      let responseCount = 0;
      for (const doc of snap.docs) {
        const d = doc.data() || {};
        const category = String(d.kategori || "lainnya");
        categories[category] = (categories[category] || 0) + 1;
        if (d.status === "Selesai") completed++;
        const created = d.waktuMasuk && d.waktuMasuk.toMillis ? d.waktuMasuk.toMillis() : null;
        const replied = d.firstReplyAt && d.firstReplyAt.toMillis ? d.firstReplyAt.toMillis() : null;
        if (created !== null && replied !== null && replied >= created) {
          responseTotal += replied - created;
          responseCount++;
        }
      }
      return {
        sampleSize: snap.size,
        categories,
        completed,
        completionRate: snap.size ? completed / snap.size : 0,
        averageResponseMinutes: responseCount ? Math.round(responseTotal / responseCount / 60000) : null,
        limited: snap.size === 500,
      };
    },
);

exports.adminCsGetComplaintContext = onCall(
    {region: REGION, timeoutSeconds: 30},
    async (request) => {
      requireCs(request);
      const ticketId = cleanText(request.data && request.data.ticketId, 150, true);
      const ticket = await db.collection("keluhan_pelanggan").doc(ticketId).get();
      if (!ticket.exists) throw new HttpsError("not-found", "Keluhan tidak ditemukan.");
      const data = ticket.data() || {};
      const uid = typeof data.uid === "string" ? data.uid : "";
      const transactionId = typeof data.transactionId === "string" ? data.transactionId : "";
      const [userSnap, transactionSnap] = await Promise.all([
        uid ? db.collection("users").doc(uid).get() : Promise.resolve(null),
        transactionId ? db.collection("transaction_requests").doc(transactionId).get() : Promise.resolve(null),
      ]);
      const user = userSnap && userSnap.exists ? userSnap.data() || {} : {};
      const transaction = transactionSnap && transactionSnap.exists
        ? transactionSnap.data() || {}
        : null;
      const safeTransaction = transaction && transaction.uid === uid ? transaction : null;
      return {
        user: {
          uid,
          name: String(user.nama || user.name || user.displayName || data.namaUser || "Pengguna"),
          email: String(user.email || ""),
          phone: String(user.phone || data.phoneUser || ""),
          member: String(user.member || ""),
          kycStatus: String(user.kycStatus || ""),
          accountStatus: String(user.status || ""),
        },
        transaction: safeTransaction ? {
          id: transactionId,
          productName: String(safeTransaction.productName || safeTransaction.buyer_sku_code || safeTransaction.sku || ""),
          category: String(safeTransaction.category || ""),
          status: String(safeTransaction.status || ""),
          amount: Number.isSafeInteger(safeTransaction.trustedPrice) ? safeTransaction.trustedPrice : (Number.isSafeInteger(safeTransaction.amount) ? safeTransaction.amount : null),
          createdAt: safeTransaction.createdAt && safeTransaction.createdAt.toMillis
            ? safeTransaction.createdAt.toMillis() : null,
        } : null,
      };
    },
);

exports.adminCsRequestRefund = onCall(
    {region: REGION, timeoutSeconds: 30},
    async (request) => {
      const role = requireCs(request);
      const ticketId = cleanText(request.data && request.data.ticketId, 150, true);
      const reason = cleanText(request.data && request.data.reason, 500, true);
      const ref = db.collection("keluhan_pelanggan").doc(ticketId);
      const auditRef = db.collection("audit_logs").doc();
      await db.runTransaction(async (tx) => {
        const ticket = await tx.get(ref);
        if (!ticket.exists) throw new HttpsError("not-found", "Keluhan tidak ditemukan.");
        const data = ticket.data() || {};
        const transactionId = cleanText(data.transactionId, 150, true);
        const transaction = await tx.get(db.collection("transaction_requests").doc(transactionId));
        if (!transaction.exists || (transaction.data() || {}).uid !== data.uid) {
          throw new HttpsError("not-found", "Transaksi terkait tidak ditemukan untuk pengguna ini.");
        }
        if (data.refundRequest && data.refundRequest.status === "REQUESTED") {
          throw new HttpsError("already-exists", "Permintaan refund sudah diajukan.");
        }
        const now = admin.firestore.FieldValue.serverTimestamp();
        tx.update(ref, {
          refundRequest: {
            status: "REQUESTED",
            reason,
            requestedBy: request.auth.uid,
            requestedAt: now,
            transactionId,
          },
          updatedAt: now,
        });
        tx.create(auditRef, {
          action: "CS_REFUND_REQUESTED",
          actorUid: request.auth.uid,
          actorRole: role,
          resourcePath: ref.path,
          resourceId: transactionId,
          reason,
          status: "SUCCESS",
          createdAt: now,
        });
      });
      return {success: true, status: "REQUESTED"};
    },
);

exports.adminCsRecheckDigiflazzStatus = onCall(
    {region: REGION, timeoutSeconds: 30, secrets: [DIGIFLAZZ_USERNAME, DIGIFLAZZ_API_KEY]},
    async (request) => {
      const role = requireCs(request);
      const ticketId = cleanText(request.data && request.data.ticketId, 150, true);
      const ticketRef = db.collection("keluhan_pelanggan").doc(ticketId);
      const ticketSnap = await ticketRef.get();
      if (!ticketSnap.exists) throw new HttpsError("not-found", "Keluhan tidak ditemukan.");
      const ticket = ticketSnap.data() || {};
      const transactionId = cleanText(ticket.transactionId, 150, true);
      const requestRef = db.collection("transaction_requests").doc(transactionId);
      const requestSnap = await requestRef.get();
      if (!requestSnap.exists) throw new HttpsError("not-found", "Data permintaan transaksi tidak ditemukan.");
      const txData = requestSnap.data() || {};
      if (txData.uid !== ticket.uid) {
        throw new HttpsError("permission-denied", "Transaksi bukan milik pengguna keluhan.");
      }
      const currentStatus = cleanText(txData.status, 40).toUpperCase();
      if (!["PROCESSING", "PENDING"].includes(currentStatus)) {
        throw new HttpsError("failed-precondition", "Cek ulang hanya tersedia untuk transaksi yang masih diproses.");
      }
      const providerRefId = cleanText(txData.providerRefId, 150, true);
      const sku = cleanText(txData.buyer_sku_code || txData.sku, 150, true);
      const customerNo = cleanText(txData.customerNo || txData.customer_no, 100, true);
      const type = cleanText(txData.type || txData.category, 50).toLowerCase();
      if (type.includes("pasca") || type.includes("postpaid")) {
        throw new HttpsError("failed-precondition", "Pengecekan pascabayar memerlukan command status khusus dan belum diaktifkan pada alur transaksi ini.");
      }
      const created = txData.providerSubmissionStartedAt || txData.createdAt;
      const createdMs = created && typeof created.toMillis === "function" ? created.toMillis() : 0;
      const nowMs = Date.now();
      if (!createdMs || nowMs - createdMs > 90 * 24 * 60 * 60 * 1000) {
        throw new HttpsError("failed-precondition", "Cek status ditolak: transaksi lebih dari 90 hari atau waktu tidak tersedia.");
      }
      if (nowMs - createdMs < 60_000) {
        throw new HttpsError("resource-exhausted", "Tunggu minimal 1 menit setelah pengiriman provider sebelum cek status.");
      }
      const username = cleanText(DIGIFLAZZ_USERNAME.value(), 200, true);
      const apiKey = cleanText(DIGIFLAZZ_API_KEY.value(), 500, true);
      const now = admin.firestore.Timestamp.fromMillis(nowMs);
      await db.runTransaction(async (tx) => {
        const latest = await tx.get(requestRef);
        if (!latest.exists) throw new HttpsError("not-found", "Transaksi tidak ditemukan.");
        const data = latest.data() || {};
        const lastManual = data.lastProviderCheckAt && typeof data.lastProviderCheckAt.toMillis === "function"
          ? data.lastProviderCheckAt.toMillis() : 0;
        const lastScheduled = data.lastReconciledAt && typeof data.lastReconciledAt.toMillis === "function"
          ? data.lastReconciledAt.toMillis() : 0;
        const last = Math.max(lastManual, lastScheduled, createdMs);
        if (nowMs - last < 60_000) {
          throw new HttpsError("resource-exhausted", "Tunggu minimal 1 menit sebelum cek status berikutnya.");
        }
        if (data.providerRefId !== providerRefId ||
            !["PROCESSING", "PENDING"].includes(cleanText(data.status, 40).toUpperCase())) {
          throw new HttpsError("failed-precondition", "Status transaksi berubah. Muat ulang data keluhan.");
        }
        tx.update(requestRef, {lastProviderCheckAt: now});
      });
      const signature = crypto.createHash("md5")
          .update(username + apiKey + providerRefId, "utf8").digest("hex");
      const response = await fetch("https://api.digiflazz.com/v1/transaction", {
        method: "POST",
        headers: {"Content-Type": "application/json"},
        signal: AbortSignal.timeout(15_000),
        body: JSON.stringify({
          username,
          buyer_sku_code: sku,
          customer_no: customerNo,
          ref_id: providerRefId,
          sign: signature,
        }),
      });
      if (!response.ok) {
        throw new HttpsError("unavailable", "Digiflazz belum dapat dihubungi. Coba lagi setelah 1 menit.");
      }
      const payload = await response.json();
      const provider = payload && payload.data ? payload.data : payload;
      const result = {
        status: cleanText(provider.status, 40),
        rc: cleanText(provider.rc, 40),
        message: cleanText(provider.message, 500),
        sn: cleanText(provider.sn, 200),
        checkedAt: now,
        checkedBy: request.auth.uid,
      };
      await requestRef.update({
        providerCheckResult: result,
        providerStatus: result.status || txData.providerStatus || null,
        providerRc: result.rc || txData.providerRc || null,
        providerMessage: result.message || txData.providerMessage || null,
        providerSn: result.sn || txData.providerSn || null,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      await ticketRef.update({
        lastProviderCheck: {
          status: result.status,
          rc: result.rc,
          message: result.message,
          checkedAt: now,
        },
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      await db.collection("audit_logs").add({
        action: "CS_DIGIFLAZZ_STATUS_CHECK",
        actorUid: request.auth.uid,
        actorRole: role,
        resourcePath: requestRef.path,
        resourceId: transactionId,
        status: "SUCCESS",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      return {status: result.status, rc: result.rc, message: result.message, sn: result.sn};
    },
);
