import { createHash } from "node:crypto";
import { isAllowedAdminCsClaims, verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import {
  beginTransaction, commitTransaction, createWrite, decodeDocument,
  getDocument, queryDocuments, rollbackTransaction, updateWrite,
} from "../_shared/firestore_rest.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const DB_ROOT = `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents`;

function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: corsHeaders });
}
function b64url(value: Uint8Array | string): string {
  const bytes = typeof value === "string" ? new TextEncoder().encode(value) : value;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}
function pemBytes(pem: string): Uint8Array {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const binary = atob(body);
  return Uint8Array.from(binary, (c) => c.charCodeAt(0));
}
let cachedAccessToken: { value: string; expiresAt: number } | null = null;
async function googleAccessToken(): Promise<string> {
  if (cachedAccessToken && cachedAccessToken.expiresAt > Date.now() + 60_000) return cachedAccessToken.value;
  const raw = Deno.env.get("FIREBASE_CS_SERVICE_ACCOUNT_JSON") ||
    Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "";
  if (!raw) throw new Error("firebase_service_account_not_configured");
  const account = JSON.parse(raw);
  if (!account.client_email || !account.private_key) throw new Error("invalid_service_account");
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const body = b64url(JSON.stringify({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/datastore",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = `${head}.${body}`;
  const pkcs8 = pemBytes(account.private_key);
  const keyData = new ArrayBuffer(pkcs8.byteLength);
  new Uint8Array(keyData).set(pkcs8);
  const key = await crypto.subtle.importKey(
    "pkcs8", keyData,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned),
  ));
  const assertion = `${unsigned}.${b64url(signature)}`;
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error("google_oauth_failed");
  const token = await response.json();
  cachedAccessToken = { value: token.access_token, expiresAt: Date.now() + token.expires_in * 1000 };
  return token.access_token;
}
function toFirestore(value: unknown): Record<string, unknown> {
  if (value === null) return { nullValue: null };
  if (typeof value === "string") {
    if (/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(value)) {
      return { timestampValue: value };
    }
    return { stringValue: value };
  }
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number" && Number.isInteger(value)) return { integerValue: String(value) };
  if (typeof value === "number") return { doubleValue: value };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(toFirestore) } };
  if (value && typeof value === "object" && !("seconds" in value)) {
    return { mapValue: { fields: Object.fromEntries(Object.entries(value).map(([k, v]) => [k, toFirestore(v)])) } };
  }
  return { stringValue: String(value) };
}
function fromFirestore(value: Record<string, any> | undefined): any {
  if (!value) return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return value.doubleValue;
  if ("booleanValue" in value) return value.booleanValue;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("arrayValue" in value) return (value.arrayValue.values || []).map(fromFirestore);
  if ("mapValue" in value) return Object.fromEntries(Object.entries(value.mapValue.fields || {}).map(([k, v]) => [k, fromFirestore(v as any)]));
  return null;
}
function decodeDoc(doc: Record<string, any>): Record<string, any> {
  return Object.fromEntries(Object.entries(doc.fields || {}).map(([k, v]) => [k, fromFirestore(v as any)]));
}
async function fsRequest(path: string, init: RequestInit = {}): Promise<any> {
  const token = await googleAccessToken();
  const response = await fetch(`${DB_ROOT}/${path}`, {
    ...init,
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json", ...(init.headers || {}) },
  });
  if (response.status === 404) return null;
  const payload = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(`firestore_http_${response.status}`);
  return payload;
}
async function getDoc(path: string): Promise<Record<string, any> | null> {
  const doc = await fsRequest(path);
  return doc ? decodeDoc(doc) : null;
}
async function createDoc(collection: string, id: string, data: Record<string, unknown>): Promise<void> {
  const fields = Object.fromEntries(Object.entries(data).map(([k, v]) => [k, toFirestore(v)]));
  await fsRequest(`${collection}?documentId=${encodeURIComponent(id)}`, {
    method: "POST", body: JSON.stringify({ fields }),
  });
}
async function patchDoc(path: string, data: Record<string, unknown>): Promise<void> {
  const fields = Object.fromEntries(Object.entries(data).map(([k, v]) => [k, toFirestore(v)]));
  const mask = Object.keys(data).map((k) => `updateMask.fieldPaths=${encodeURIComponent(k)}`).join("&");
  await fsRequest(`${path}?${mask}`, { method: "PATCH", body: JSON.stringify({ fields }) });
}
async function deleteDoc(path: string): Promise<void> {
  await fsRequest(path, { method: "DELETE" });
}
async function listDocs(collection: string, limit = 500): Promise<Record<string, any>[]> {
  const data = await fsRequest(`${collection}?pageSize=${limit}`);
  return (data?.documents || []).map(decodeDoc);
}
function safeString(value: unknown, max: number): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const bearer = (request.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
  const tokenClaims = await verifyFirebaseIdToken(bearer, {projectId: PROJECT_ID});
  if (!tokenClaims) return json({ error: "unauthorized" }, 401);
  if (!isAllowedAdminCsClaims(tokenClaims)) return json({ error: "forbidden" }, 403);
  const actorUid = tokenClaims.sub as string;
  const role = tokenClaims.adminRole as string;

  let input: Record<string, any>;
  try { input = await request.json(); } catch { return json({ error: "invalid_json" }, 400); }
  const action = safeString(input.action, 40);
  const ticketId = safeString(input.ticketId, 150);
  if (!action) return json({ error: "invalid_action" }, 400);

  try {
    if (action === "report") {
      const docs = await queryDocuments("keluhan_pelanggan", [], 500, undefined,
        { field: "waktuMasuk", direction: "DESCENDING" });
      const rows = docs.map((doc) => decodeDocument(doc));
      const categories: Record<string, number> = {};
      let completed = 0, responseTotal = 0, responseCount = 0;
      for (const data of rows) {
        const category = safeString(data.kategori || "lainnya", 100) || "lainnya";
        categories[category] = (categories[category] || 0) + 1;
        if (data.status === "Selesai") completed++;
        const created = Date.parse(String(data.waktuMasuk || ""));
        const replied = Date.parse(String(data.firstReplyAt || ""));
        if (Number.isFinite(created) && Number.isFinite(replied) && replied >= created) {
          responseTotal += replied - created;
          responseCount++;
        }
      }
      return json({
        sampleSize: rows.length,
        categories,
        completed,
        completionRate: rows.length ? completed / rows.length : 0,
        averageResponseMinutes: responseCount ? Math.round(responseTotal / responseCount / 60_000) : null,
        limited: rows.length === 500,
      });
    }
    if (!ticketId) return json({ error: "ticket_required" }, 400);
    const ticket = await getDoc(`keluhan_pelanggan/${encodeURIComponent(ticketId)}`);
    if (!ticket) return json({ error: "ticket_not_found" }, 404);

    if (action === "reply") {
      const message = safeString(input.message, 2000);
      if (!message) return json({ error: "message_required" }, 400);
      if (input.status !== undefined && !["Pending", "Diproses", "Selesai", "Ditolak"].includes(input.status)) {
        return json({ error: "invalid_status" }, 400);
      }
      const transaction = await beginTransaction();
      try {
        const ticketDoc = await getDocument(`keluhan_pelanggan/${encodeURIComponent(ticketId)}`, transaction);
        if (!ticketDoc) {
          await rollbackTransaction(transaction);
          return json({ error: "ticket_not_found" }, 404);
        }
        const current = decodeDocument(ticketDoc);
        const uid = safeString(current.uid, 128);
        if (!uid) {
          await rollbackTransaction(transaction);
          return json({ error: "ticket_owner_missing" }, 409);
        }
        const now = new Date().toISOString();
        const replyId = crypto.randomUUID();
        const patch: Record<string, unknown> = {
          ...(current.firstReplyAt ? {} : { firstReplyAt: now }),
          lastReply: message,
          lastReplyAt: now,
          lastRepliedBy: actorUid,
          updatedAt: now,
          status: input.status || (current.status === "Pending" ? "Diproses" : current.status),
        };
        await commitTransaction(transaction, [
          createWrite(`keluhan_pelanggan/${encodeURIComponent(ticketId)}/percakapan`, replyId, {
            senderUid: actorUid, senderRole: role, message, visibility: "public", createdAt: now,
          }),
          updateWrite("keluhan_pelanggan", encodeURIComponent(ticketId), patch, ticketDoc.updateTime || ""),
          createWrite("notifikasi", crypto.randomUUID(), {
            uid, tipe: "keluhan", judul: "Balasan Customer Service",
            pesan: "Ada balasan baru untuk keluhan Anda.", status: "baru", ticketId, timestamp: now,
          }),
          createWrite("audit_logs", crypto.randomUUID(), {
            action: "CS_COMPLAINT_REPLY", actorUid, actorRole: String(role),
            resourcePath: `keluhan_pelanggan/${ticketId}`, status: "SUCCESS", createdAt: now,
          }),
        ]);
        return json({ success: true, uid, ticketId, replyId });
      } catch (error) {
        await rollbackTransaction(transaction).catch(() => undefined);
        throw error;
      }
    }
    if (action === "update") {
      const transaction = await beginTransaction();
      try {
        const ticketDoc = await getDocument(`keluhan_pelanggan/${encodeURIComponent(ticketId)}`, transaction);
        if (!ticketDoc) {
          await rollbackTransaction(transaction);
          return json({ error: "ticket_not_found" }, 404);
        }
        const patch: Record<string, unknown> = { updatedAt: new Date().toISOString() };
        if (input.status !== undefined) {
          if (!["Pending", "Diproses", "Selesai", "Ditolak"].includes(input.status)) {
            await rollbackTransaction(transaction);
            return json({ error: "invalid_status" }, 400);
          }
          patch.status = input.status;
        }
        if (input.priority !== undefined) {
          if (!["Rendah", "Normal", "Tinggi", "Urgent"].includes(input.priority)) {
            await rollbackTransaction(transaction);
            return json({ error: "invalid_priority" }, 400);
          }
          patch.priority = input.priority;
        }
        if (input.assigneeUid !== undefined) {
          const assignee = safeString(input.assigneeUid, 128);
          if (!assignee) {
            await rollbackTransaction(transaction);
            return json({ error: "invalid_assignee" }, 400);
          }
          patch.assigneeUid = assignee;
        }
        const writes = [
          updateWrite("keluhan_pelanggan", encodeURIComponent(ticketId), patch, ticketDoc.updateTime || ""),
        ];
        if (input.internalNote !== undefined) {
          const note = safeString(input.internalNote, 2000);
          if (!note) {
            await rollbackTransaction(transaction);
            return json({ error: "note_required" }, 400);
          }
          writes.push(createWrite(`keluhan_pelanggan/${encodeURIComponent(ticketId)}/catatan_internal`, crypto.randomUUID(), {
            note, createdBy: actorUid, createdAt: new Date().toISOString(),
          }));
        }
        writes.push(createWrite("audit_logs", crypto.randomUUID(), {
          action: "CS_COMPLAINT_UPDATE", actorUid, actorRole: String(role),
          resourcePath: `keluhan_pelanggan/${ticketId}`, status: "SUCCESS",
          changes: Object.keys(patch), createdAt: new Date().toISOString(),
        }));
        await commitTransaction(transaction, writes);
        return json({ success: true });
      } catch (error) {
        await rollbackTransaction(transaction).catch(() => undefined);
        throw error;
      }
    }
    if (action === "context") {
      const uid = safeString(ticket.uid, 128);
      const user = uid ? await getDoc(`users/${encodeURIComponent(uid)}`) : null;
      const txId = safeString(ticket.transactionId, 150);
      const transaction = txId ? await getDoc(`transaction_requests/${encodeURIComponent(txId)}`) : null;
      const safeTransaction = transaction && transaction.uid === uid ? transaction : null;
      const createdAt = safeTransaction ? Date.parse(String(safeTransaction.createdAt || "")) : NaN;
      return json({
        user: {
          uid,
          name: safeString(user?.nama || user?.name || user?.displayName || ticket.namaUser || "Pengguna", 120),
          email: safeString(user?.email, 160),
          phone: safeString(user?.phone || ticket.phoneUser, 40),
          member: safeString(user?.member, 40),
          kycStatus: safeString(user?.kycStatus, 40),
          accountStatus: safeString(user?.status, 40),
        },
        transaction: safeTransaction ? {
          id: txId,
          productName: safeString(safeTransaction.productName || safeTransaction.buyer_sku_code || safeTransaction.sku, 160),
          category: safeString(safeTransaction.category, 80),
          status: safeString(safeTransaction.status, 40),
          amount: Number.isSafeInteger(safeTransaction.trustedPrice) ? safeTransaction.trustedPrice :
            (Number.isSafeInteger(safeTransaction.amount) ? safeTransaction.amount : null),
          createdAt: Number.isFinite(createdAt) ? createdAt : null,
        } : null,
      });
    }
    if (action === "refund_request") {
      const reason = safeString(input.reason, 500);
      const txId = safeString(ticket.transactionId, 150);
      if (!reason || !txId) return json({ error: "refund_requires_reason_and_transaction" }, 400);
      const transaction = await getDoc(`transaction_requests/${encodeURIComponent(txId)}`);
      if (!transaction || transaction.uid !== ticket.uid) return json({ error: "related_transaction_not_found" }, 404);
      if (ticket.refundRequest && typeof ticket.refundRequest === "object" &&
          ticket.refundRequest.status === "REQUESTED") {
        return json({ success: true, reused: true, status: "REQUESTED" });
      }
      const now = new Date().toISOString();
      const requestPath = `refund_requests/${encodeURIComponent(ticketId)}`;
      try {
        await createDoc("refund_requests", ticketId, {
          ticketId, transactionId: txId, uid: safeString(ticket.uid, 128),
          reason, status: "REQUESTED", requestedBy: actorUid, createdAt: now,
        });
      } catch (error) {
        if (!(error instanceof Error) || !error.message.includes("firestore_http_409")) throw error;
        const existing = await getDoc(requestPath);
        if (existing) {
          await patchDoc(`keluhan_pelanggan/${encodeURIComponent(ticketId)}`, {
            refundRequest: {
              status: "REQUESTED",
              reason: safeString(existing.reason, 500),
              requestedBy: safeString(existing.requestedBy, 128),
              requestedAt: existing.createdAt,
              transactionId: txId,
            },
            updatedAt: now,
          });
          return json({ success: true, reused: true, status: "REQUESTED", balanceChanged: false });
        }
        throw error;
      }
      await patchDoc(`keluhan_pelanggan/${encodeURIComponent(ticketId)}`, {
        refundRequest: { status: "REQUESTED", reason, requestedBy: actorUid, requestedAt: now, transactionId: txId },
        updatedAt: now,
      });
      await createDoc("audit_logs", crypto.randomUUID(), {
        action: "CS_REFUND_REQUESTED",
        actorUid,
        actorRole: String(role),
        resourcePath: `keluhan_pelanggan/${ticketId}`,
        resourceId: txId,
        reason,
        status: "SUCCESS",
        createdAt: now,
      });
      return json({ success: true, status: "REQUESTED", balanceChanged: false });
    }
    if (action === "recheck_provider") {
      const txId = safeString(ticket.transactionId, 150);
      if (!txId) return json({ error: "transaction_required" }, 400);
      const txData = await getDoc(`transaction_requests/${encodeURIComponent(txId)}`);
      if (!txData) return json({ error: "transaction_not_found" }, 404);
      if (txData.uid !== ticket.uid) return json({ error: "transaction_owner_mismatch" }, 403);
      const currentStatus = safeString(txData.status, 40).toUpperCase();
      if (!["PROCESSING", "PENDING"].includes(currentStatus)) {
        return json({ error: "transaction_not_pending" }, 409);
      }
      const providerRefId = safeString(txData.providerRefId, 150);
      const sku = safeString(txData.buyer_sku_code || txData.sku, 150);
      const customerNo = safeString(txData.customerNo || txData.customer_no, 100);
      const type = safeString(txData.type || txData.category, 50).toLowerCase();
      if (!providerRefId || !sku || !customerNo) return json({ error: "provider_reference_incomplete" }, 409);
      if (type.includes("pasca") || type.includes("postpaid")) {
        return json({ error: "postpaid_status_command_not_supported" }, 409);
      }
      const createdAt = Date.parse(String(txData.providerSubmissionStartedAt || txData.createdAt || ""));
      const nowMs = Date.now();
      if (!Number.isFinite(createdAt) || nowMs - createdAt > 90 * 24 * 60 * 60 * 1000) {
        return json({ error: "transaction_too_old_or_missing_timestamp" }, 409);
      }
      if (nowMs - createdAt < 60_000) return json({ error: "wait_one_minute_after_submission" }, 429);
      const username = Deno.env.get("DIGIFLAZZ_USERNAME") || "";
      const apiKey = Deno.env.get("DIGIFLAZZ_API_KEY") || "";
      if (!username || !apiKey) return json({ error: "digiflazz_credentials_not_configured_in_supabase" }, 503);
      const lastManual = Date.parse(String(txData.lastProviderCheckAt || ""));
      const lastScheduled = Date.parse(String(txData.lastReconciledAt || ""));
      const last = Math.max(Number.isFinite(lastManual) ? lastManual : 0,
        Number.isFinite(lastScheduled) ? lastScheduled : 0, createdAt);
      if (nowMs - last < 60_000) return json({ error: "provider_check_rate_limited" }, 429);
      const now = new Date(nowMs).toISOString();
      const lockPath = `provider_check_locks/${encodeURIComponent(txId)}`;
      try {
        await createDoc("provider_check_locks", txId, { lockedAt: now, actorUid });
      } catch (error) {
        if (!(error instanceof Error) || !error.message.includes("firestore_http_409")) throw error;
        const previousLock = await getDoc(lockPath);
        const lockedAt = Date.parse(String(previousLock?.lockedAt || ""));
        if (Number.isFinite(lockedAt) && nowMs - lockedAt < 60_000) {
          return json({ error: "provider_check_already_running" }, 429);
        }
        await deleteDoc(lockPath);
        try {
          await createDoc("provider_check_locks", txId, { lockedAt: now, actorUid });
        } catch {
          return json({ error: "provider_check_already_running" }, 429);
        }
      }
      try {
        await patchDoc(`transaction_requests/${encodeURIComponent(txId)}`, { lastProviderCheckAt: now });
        const signature = createHash("md5").update(username + apiKey + providerRefId, "utf8").digest("hex");
        const response = await fetch("https://api.digiflazz.com/v1/transaction", {
          method: "POST",
          headers: { "content-type": "application/json" },
          signal: AbortSignal.timeout(15_000),
          body: JSON.stringify({ username, buyer_sku_code: sku, customer_no: customerNo, ref_id: providerRefId, sign: signature }),
        });
        if (!response.ok) return json({ error: "digiflazz_unavailable" }, 503);
        const payload = await response.json();
        const provider = payload && payload.data ? payload.data : payload;
        const result = {
          status: safeString(provider.status, 40),
          rc: safeString(provider.rc, 40),
          message: safeString(provider.message, 500),
          sn: safeString(provider.sn, 200),
        };
        await patchDoc(`transaction_requests/${encodeURIComponent(txId)}`, {
          providerCheckResult: { ...result, checkedAt: now, checkedBy: actorUid },
          providerStatus: result.status || txData.providerStatus || null,
          providerRc: result.rc || txData.providerRc || null,
          providerMessage: result.message || txData.providerMessage || null,
          providerSn: result.sn || txData.providerSn || null,
          updatedAt: now,
        });
        await patchDoc(`keluhan_pelanggan/${encodeURIComponent(ticketId)}`, {
          lastProviderCheck: { ...result, checkedAt: now },
          updatedAt: now,
        });
        await createDoc("audit_logs", crypto.randomUUID(), {
          action: "CS_DIGIFLAZZ_STATUS_CHECK",
          actorUid,
          actorRole: String(role),
          resourcePath: `transaction_requests/${txId}`,
          resourceId: txId,
          status: "SUCCESS",
          createdAt: now,
        });
        return json(result);
      } finally {
        await deleteDoc(lockPath).catch(() => undefined);
      }
    }
    return json({ error: "unknown_action" }, 400);
  } catch {
    return json({ error: "customer_support_operation_failed" }, 503);
  }
});
