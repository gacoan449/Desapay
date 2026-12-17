"use strict";

const admin = require("firebase-admin");
const {onCall, HttpsError} = require("firebase-functions/v2/https");

const db = admin.firestore();
const REGION = "asia-southeast2";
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
        transactionId ? db.collection("transactions").doc(transactionId).get() : Promise.resolve(null),
      ]);
      const user = userSnap && userSnap.exists ? userSnap.data() || {} : {};
      const transaction = transactionSnap && transactionSnap.exists
        ? transactionSnap.data() || {}
        : null;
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
        transaction: transaction ? {
          id: transactionId,
          productName: String(transaction.productName || transaction.sku || ""),
          category: String(transaction.category || ""),
          status: String(transaction.status || ""),
          amount: Number.isSafeInteger(transaction.amount) ? transaction.amount : null,
          createdAt: transaction.createdAt && transaction.createdAt.toMillis
            ? transaction.createdAt.toMillis() : null,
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
        const transaction = await tx.get(db.collection("transactions").doc(transactionId));
        if (!transaction.exists) {
          throw new HttpsError("not-found", "Transaksi terkait tidak ditemukan.");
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
