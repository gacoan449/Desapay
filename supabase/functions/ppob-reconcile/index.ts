import { createHash } from "node:crypto";
import {
  commitWrites, decodeDocument, documentId, queryDocuments, updateWrite,
} from "../_shared/firestore_rest.ts";
import { lookupDigiflazzTransaction } from "../ppob/providers/digiflazz_transaction.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const SECRET = Deno.env.get("RECONCILE_CRON_SECRET") || "";
type Json = Record<string, unknown>;
function json(body: Json, status = 200): Response {
  return Response.json(body, { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
}
function text(value: unknown, max = 300): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}
function equal(a: string, b: string): boolean {
  if (!a || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
function credentials() {
  const username = Deno.env.get("DIGIFLAZZ_USERNAME") || "";
  const apiKey = Deno.env.get("DIGIFLAZZ_API_KEY") || "";
  if (!username || !apiKey) throw new Error("digiflazz_credentials_missing");
  return { username, apiKey, baseUrl: (Deno.env.get("DIGIFLAZZ_PROXY_URL") || "https://api.digiflazz.com/v1").replace(/\/$/, "") };
}
function eventId(txId: string, result: unknown): string {
  return "reconcile:" + txId + ":" + createHash("sha256").update(JSON.stringify(result), "utf8").digest("hex");
}
async function rest(path: string, init: RequestInit = {}) {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("backend_not_configured");
  const response = await fetch(SUPABASE_URL + "/rest/v1/" + path, {
    ...init,
    headers: {
      apikey: SERVICE_KEY,
      authorization: "Bearer " + SERVICE_KEY,
      "content-type": "application/json",
      ...(init.headers || {}),
    },
  });
  const body = await response.json().catch(() => null);
  if (!response.ok) throw new Error("backend_http_" + response.status);
  return body;
}
async function notifyLegacy(uid: string, refId: string, product: string, status: "SUCCESS" | "FAILED") {
  const success = status === "SUCCESS";
  const key = "legacy_ppob_" + createHash("sha256").update(refId, "utf8").digest("hex") + "_" + status.toLowerCase();
  await rest("app_notifications?on_conflict=idempotency_key", {
    method: "POST",
    headers: { Prefer: "resolution=ignore-duplicates,return=minimal" },
    body: JSON.stringify({
      audience: "user",
      target_uid: uid,
      category: "transaksi",
      title: success ? "Transaksi berhasil" : "Transaksi gagal",
      body: success ? "Transaksi " + product.slice(0, 100) + " berhasil." : "Transaksi " + product.slice(0, 100) + " gagal.",
      status: success ? "sukses" : "gagal",
      visible_in_inbox: true,
      route_target: "transactions",
      idempotency_key: key,
      created_by: uid,
    }),
  });
}
// Menyapu voucher PPOB yang masih terkunci, termasuk yang tersangkut sebelumnya.
async function settleLockedVouchers() {
  const query = new URLSearchParams({
    select: "user_id,order_ref",
    status: "eq.LOCKED",
    order_ref: "like.dp-*",
    order: "updated_at.asc",
    limit: "100",
  });
  const rows = await rest("user_vouchers?" + query.toString()) as Json[];
  let settled = 0, errors = 0;
  for (const row of rows || []) {
    const ref = text(row.order_ref, 180);
    try {
      const result = await rest("rpc/settle_voucher_for_order", {
        method: "POST",
        body: JSON.stringify({
          p_category: "PPOB",
          p_order_ref: ref,
          p_idempotency_key: "ppob-settle:" + ref,
          p_user_id: row.user_id,
          p_allow_missing: false,
        }),
      });
      if (result?.ok !== true) errors++;
      else if (result.settled) settled++;
    } catch (error) {
      errors++;
      console.error("voucher settlement failed", error instanceof Error ? error.message : "unknown");
    }
  }
  return { settled, errors };
}

async function reconcileLegacy(batchSize: number) {
  if (batchSize <= 0) return { processed: 0, success: 0, failed: 0, skipped: 0 };
  const docs = await queryDocuments("transaction_requests", [
    { field: "digiflazzSent", value: true },
    { field: "status", value: ["WAITING", "PROCESSING", "PENDING", "REFUND_PENDING"], op: "IN" },
  ], batchSize, undefined, { field: "updatedAt", direction: "ASCENDING" });
  let processed = 0, success = 0, failed = 0, skipped = 0;
  for (const doc of docs) {
    const data = decodeDocument(doc) as Json;
    const uid = text(data.uid, 128);
    const refId = text(data.providerRefId || data.refId || data.ref_id, 180);
    const sku = text(data.buyer_sku_code || data.sku, 100);
    const customerNo = text(data.customer_no || data.customerNo, 100);
    if (!uid || !refId || !sku || !customerNo) { skipped++; continue; }
    try {
      const result = await lookupDigiflazzTransaction(credentials(), {
        buyerSkuCode: sku, customerNo, refId,
      });
      processed++;
      if (result.outcome === "SUCCESS" || result.outcome === "FAILED") {
        const status = result.outcome;
        await commitWrites([updateWrite("transaction_requests", documentId(doc), {
          status,
          providerStatus: result.providerStatus || "",
          providerMessage: result.message || "",
          providerSn: result.serialNumber || "",
          reconciledAt: new Date().toISOString(),
          updatedAt: new Date().toISOString(),
        }, doc.updateTime || "")]);
        await notifyLegacy(uid, refId, text(data.productName || sku, 100), status);
        if (status === "SUCCESS") success++; else failed++;
      }
    } catch (error) {
      console.error("legacy PPOB reconciliation item failed", documentId(doc), error instanceof Error ? error.message : "unknown");
      skipped++;
    }
  }
  return { processed, success, failed, skipped };
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const supplied = request.headers.get("x-reconcile-secret") || "";
  if (!SECRET || !equal(SECRET, supplied)) return json({ error: "unauthorized" }, 401);
  let input: Json = {};
  try {
    const raw = await request.text();
    if (raw.trim()) input = JSON.parse(raw) as Json;
  } catch {
    return json({ error: "invalid_json" }, 400);
  }
  const requestedBatch = Number(input.batch_size ?? 20);
  const batchSize = Number.isFinite(requestedBatch) ? Math.min(50, Math.max(1, Math.trunc(requestedBatch))) : 20;

  try {
    const released = await rest("rpc/release_expired_ppob_reservations", { method: "POST", body: "{}" });
    const cutoff = new Date(Date.now() - 120_000).toISOString();
    const query = new URLSearchParams({
      select: "id,user_id,ref_id,sku,customer_no,product_name,status,amount,reserved_amount,debit_applied,reversal_applied",
      status: "in.(SUBMITTING,PENDING_PROVIDER,UNKNOWN)",
      updated_at: "lt." + cutoff,
      order: "updated_at.asc",
      limit: String(batchSize),
    });
    const rows = await rest("wallet_provider_transactions?" + query.toString()) as Json[];
    let processed = 0, success = 0, failed = 0, unknown = 0, pending = 0;
    for (const tx of rows || []) {
      try {
        const result = await lookupDigiflazzTransaction(credentials(), {
          buyerSkuCode: text(tx.sku, 100),
          customerNo: text(tx.customer_no, 100),
          refId: text(tx.ref_id, 180),
        });
        const event = eventId(String(tx.id), result);
        const saved = await rest("rpc/record_ppob_provider_result", {
          method: "POST",
          body: JSON.stringify({
            p_transaction_id: tx.id,
            p_event_id: event,
            p_payload_hash: createHash("sha256").update(JSON.stringify(result), "utf8").digest("hex"),
            p_outcome: result.outcome,
            p_provider_status: result.providerStatus,
            p_provider_reference: result.providerReference,
            p_message: result.message,
            p_response: result.raw ?? {},
          }),
        });
        processed++;
        if (saved?.status === "SUCCEEDED") success++;
        else if (saved?.status === "FAILED") failed++;
        else if (saved?.status === "UNKNOWN") unknown++;
        else pending++;
      } catch (error) {
        console.error("PPOB reconciliation item failed", String(tx.id), error instanceof Error ? error.message : "unknown");
      }
    }

    // Keep the total selected work bounded across new-ledger and legacy rows.
    const legacy = await reconcileLegacy(Math.max(0, batchSize - (rows?.length ?? 0)));
    const vouchers = await settleLockedVouchers();
    return json({
      success: true,
      vouchersSettled: vouchers.settled,
      voucherErrors: vouchers.errors,
      batchSize,
      released: typeof released === "number" ? released : 0,
      processed: processed + legacy.processed,
      successCount: success + legacy.success,
      failedCount: failed + legacy.failed,
      unknownCount: unknown,
      pendingCount: pending,
      legacySkipped: legacy.skipped,
    });
  } catch (error) {
    console.error("PPOB reconciliation failed", error instanceof Error ? error.message : "unknown");
    return json({ error: "reconciliation_failed" }, 503);
  }
});
