import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { createHash } from "node:crypto";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { decodeDocument, getDocument, queryDocuments, createWrite, commitWrites } from "../_shared/firestore_rest.ts";
import { bootstrapLegacyWalletAccount } from "../_shared/legacy_wallet_bootstrap.ts";
import {
  lookupDigiflazzTransaction,
  submitDigiflazzTransaction,
} from "./providers/digiflazz_transaction.ts";

import { attachCors, corsPreflightResponse, withCorsJson } from "../_shared/cors.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-staging";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
// Staging safety: external Digiflazz calls are disabled unless explicitly opted in.
const DIGIFLAZZ_SIMULATION_MODE = Deno.env.get("DIGIFLAZZ_SIMULATION_MODE") !== "false";
const encoder = new TextEncoder();
type Json = Record<string, unknown>;
function text(value: unknown, max = 200): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}
function safeInteger(value: unknown): number | null {
  const n = typeof value === "number" ? value : typeof value === "string" && /^-?\d+$/.test(value) ? Number(value) : NaN;
  return Number.isSafeInteger(n) ? n : null;
}
function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}
async function sha256(value: string): Promise<string> {
  return hex(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value))));
}
function serviceHeaders(extra: HeadersInit = {}): Headers {
  const headers = new Headers(extra);
  headers.set("apikey", SERVICE_KEY);
  headers.set("authorization", `Bearer ${SERVICE_KEY}`);
  headers.set("content-type", "application/json");
  return headers;
}
async function rpc(name: string, args: Json): Promise<any> {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("wallet_backend_not_configured");
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST", headers: serviceHeaders(), body: JSON.stringify(args),
  });
  const body = await response.json().catch(() => null);
  if (!response.ok) {
    const message = text(body?.message || body?.hint || body?.details, 200);
    throw new Error(message || `wallet_rpc_${response.status}`);
  }
  return body;
}
async function selectTransaction(refId: string): Promise<Json | null> {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("wallet_backend_not_configured");
  const url = new URL(`${SUPABASE_URL}/rest/v1/wallet_provider_transactions`);
  url.searchParams.set("ref_id", `eq.${refId}`);
  url.searchParams.set("select", "*");
  url.searchParams.set("limit", "1");
  const response = await fetch(url, { headers: serviceHeaders() });
  const rows = await response.json().catch(() => null);
  if (!response.ok || !Array.isArray(rows)) throw new Error("transaction_lookup_failed");
  return rows[0] ?? null;
}
async function canViewOtherTransactions(request: Request, claims: Record<string, unknown>): Promise<boolean> {
  const role = text(claims.adminRole, 40);
  if (!["finance", "cs", "super_admin"].includes(role)) return false;
  const firebase = claims.firebase && typeof claims.firebase === "object" ? claims.firebase as Json : {};
  if (firebase.sign_in_second_factor !== "totp") return false;
  const token = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") || "";
  const apiKey = Deno.env.get("FIREBASE_WEB_API_KEY") || "";
  if (!apiKey) throw new Error("admin_claim_verification_not_configured");
  const response = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`, {
    method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ idToken: token }),
  });
  if (!response.ok) throw new Error("admin_claim_verification_failed");
  const result = await response.json() as Json;
  const user = Array.isArray(result.users) ? result.users[0] as Json | undefined : undefined;
  if (!user || user.disabled === true || user.localId !== claims.sub) return false;
  let attrs = user.customAttributes;
  if (typeof attrs === "string") { try { attrs = JSON.parse(attrs); } catch { return false; } }
  return !!attrs && typeof attrs === "object" && (attrs as Json).adminRole === role;
}
async function financeActor(request: Request, claims: Record<string, unknown>): Promise<boolean> {
  const role = text(claims.adminRole, 40);
  const firebase = claims.firebase && typeof claims.firebase === "object" ? claims.firebase as Json : {};
  if (!["finance", "super_admin"].includes(role) || firebase.sign_in_second_factor !== "totp") return false;
  const token = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") || "";
  const apiKey = Deno.env.get("FIREBASE_WEB_API_KEY") || "";
  if (!apiKey) throw new Error("admin_claim_verification_not_configured");
  const response = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`, {
    method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ idToken: token }),
  });
  if (!response.ok) throw new Error("admin_claim_verification_failed");
  const result = await response.json() as Json;
  const user = Array.isArray(result.users) ? result.users[0] as Json | undefined : undefined;
  if (!user || user.disabled === true || user.localId !== claims.sub) return false;
  let attrs = user.customAttributes;
  if (typeof attrs === "string") { try { attrs = JSON.parse(attrs); } catch { return false; } }
  return !!attrs && typeof attrs === "object" && (attrs as Json).adminRole === role;
}
async function trustedProduct(sku: string): Promise<{ price: number; product: Json }> {
  // Legacy Firestore catalogs are not always keyed by the provider SKU.
  // Try the canonical document ID first, then resolve by the stored SKU field.
  let doc = await getDocument(`products/${encodeURIComponent(sku)}`);
  if (!doc) {
    for (const field of ["sku", "buyer_sku_code", "buyerSkuCode", "code"]) {
      const matches = await queryDocuments("products", [{ field, value: sku }], 1);
      if (matches.length) {
        doc = matches[0];
        break;
      }
    }
  }
  if (!doc) throw new Error("product_not_found");
  const product = decodeDocument(doc) as Json;
  if (product.active !== true || product.isTest === true) throw new Error("product_unavailable");
  let price = safeInteger(product.sellingPrice ?? product.selling_price ?? product.hargaJual ?? product.harga_jual);
  if (price === null || price <= 0) {
    const cost = safeInteger(product.cost) ?? 0;
    const margin = safeInteger(product.margin) ?? 0;
    price = cost + margin;
  }
  if (!Number.isSafeInteger(price) || price <= 0) throw new Error("invalid_product_price");
  return { price, product };
}
function providerCredentials() {
  const username = Deno.env.get("DIGIFLAZZ_USERNAME") || "";
  const apiKey = Deno.env.get("DIGIFLAZZ_API_KEY") || "";
  if (!username || !apiKey) throw new Error("digiflazz_credentials_missing");
  return { username, apiKey, baseUrl: (Deno.env.get("DIGIFLAZZ_PROXY_URL") || "https://api.digiflazz.com/v1").replace(/\/$/, "") };
}
function providerEventHash(value: unknown): Promise<string> {
  return sha256(JSON.stringify(value ?? null));
}
async function applyProviderResult(transactionId: string, result: {
  outcome: "SUCCESS" | "FAILED" | "PENDING" | "UNKNOWN";
  providerStatus: string | null;
  providerReference: string | null;
  serialNumber: string | null;
  message: string | null;
  raw: Json | null;
}, eventId: string) {
  const payloadHash = await providerEventHash(result);
  return await rpc("record_ppob_provider_result", {
    p_transaction_id: transactionId,
    p_event_id: eventId,
    p_payload_hash: payloadHash,
    p_outcome: result.outcome,
    p_provider_status: result.providerStatus,
    p_provider_reference: result.providerReference,
    p_message: result.message,
    p_response: result.raw ?? {},
  });
}
function responseFromTransaction(tx: Json, extra: Json = {}): Json {
  const status = text(tx.status, 40);
  const success = status !== "FAILED" && status !== "REVERSED";
  return {
    success,
    ref_id: tx.ref_id,
    status,
    response: tx.provider_response ?? null,
    amount: safeInteger(tx.amount),
    saldoAkhir: extra.saldoAkhir ?? null,
    balanceDebited: tx.debit_applied === true,
    balanceRefunded: tx.reversal_applied === true,
    reused: extra.reused === true,
    ...extra,
  };
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return corsPreflightResponse(request);
  const json = (value: unknown, status = 200) => withCorsJson(request, value, status);
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ? attachCors(request, auth.response) : json({ error: "unauthorized" }, 401);
  let body: Json;
  try { body = await request.json() as Json; } catch { return json({ error: "invalid_json" }, 400); }
  const data = body.data && typeof body.data === "object" && !Array.isArray(body.data) ? body.data as Json : body;
  const action = text(body.action, 40);
  const uid = text(auth.claims.sub, 128);
  let stage = "request_received";
  try {
    const adminRole = text(auth.claims.adminRole, 40);
    if (adminRole) await writeAdminAudit({ actorUid: uid, actorRole: adminRole, action, resourceType: "ppob", metadata: data, request });
    if (action === "purchase") {
      const sku = text(data.buyer_sku_code, 100);
      const customerNo = text(data.customer_no, 100);
      const requestId = text(data.idempotency_key || data.idempotencyKey || data.request_id, 128);
      const pinAuthorizationId = text(data.pin_authorization_id, 64).toLowerCase();
      const coinAmount = safeInteger(data.coin_amount ?? data.coinAmount) ?? 0;
      const userVoucherId = text(data.user_voucher_id ?? data.userVoucherId, 64);
      const voucherCode = text(data.voucher_code ?? data.voucherCode, 24).toUpperCase();
      if (!sku || !customerNo || coinAmount < 0 || !/^[A-Za-z0-9_-]{1,128}$/.test(requestId)) return json({ error: "invalid_transaction_input" }, 400);
      if (!/^[a-f0-9]{64}$/.test(pinAuthorizationId)) return json({ error: "pin_authorization_required" }, 412);
      stage = "product_lookup";
      const { price, product } = await trustedProduct(sku);
      const refId = `dp-${uid.slice(0, 8)}-${requestId}`;
      if (refId.length > 180) return json({ error: "invalid_reference" }, 400);
      let lockedVoucher: Json | null = null;
      let serverDiscount = 0;
      if (userVoucherId || voucherCode) {
        stage = "voucher_lock";
        const lockRes = await rpc("redeem_voucher_atomic", {
          p_user_id: uid,
          p_category: "PPOB",
          p_subtotal: price,
          p_order_ref: refId,
          p_idempotency_key: `ppob-lock:${refId}`,
          p_user_voucher_id: userVoucherId || null,
          p_voucher_code: voucherCode || null,
          p_mode: "LOCK",
        });
        if (lockRes?.ok !== true) {
          return json({
            error: lockRes?.error_code || "VOUCHER_REDEEM_FAILED",
            message: lockRes?.message || "Voucher tidak dapat digunakan untuk transaksi ini.",
          }, Number(lockRes?.http_status) || 409);
        }
        lockedVoucher = lockRes;
        serverDiscount = Math.max(0, Math.min(price, Number(lockRes.discount_amount ?? 0)));
      }
      const effectiveAmount = Math.max(0, price - serverDiscount);
      const requestHash = await sha256(JSON.stringify({ uid, requestId, sku, customerNo, price: effectiveAmount, coinAmount, voucherCode }));
      try {
        stage = "wallet_bootstrap";
        await bootstrapLegacyWalletAccount(uid);
        stage = "wallet_reservation";
        const reserved = await rpc("reserve_ppob_purchase", {
          p_user_id: uid, p_idempotency_key: requestId, p_request_hash: requestHash,
          p_ref_id: refId, p_sku: sku, p_customer_no: customerNo,
          p_product_name: text(product.product_name || product.productName || product.name || sku, 200),
          p_amount: effectiveAmount, p_authorization_hash: await sha256(pinAuthorizationId),
          p_coin_amount: coinAmount,
        });
        if (reserved.reused === true) {
          const existing = await selectTransaction(refId);
          if (!existing) return json({ error: "transaction_lookup_failed" }, 503);
          if (lockedVoucher?.user_voucher_id) {
            await rpc("settle_voucher_for_order", {
              p_category: "PPOB", p_order_ref: refId, p_idempotency_key: `ppob-settle:${refId}`,
              p_user_id: uid, p_allow_missing: false,
            });
          }
          return json(responseFromTransaction(existing, { reused: true, saldoAkhir: reserved.saldoAkhir ?? null, voucherDiscount: serverDiscount }));
        }
        stage = "provider_submission";
        await rpc("mark_ppob_submitting", { p_transaction_id: reserved.id });
        const result = DIGIFLAZZ_SIMULATION_MODE
          ? { outcome: "FAILED" as const, providerStatus: "SIMULATED_FAILED", providerReference: `SIM-${refId}`, serialNumber: null, message: "staging_simulation_no_external_provider_call", raw: { simulated: true } }
          : await submitDigiflazzTransaction(providerCredentials(), {
            buyerSkuCode: sku, customerNo, refId,
          });
        const persisted = await applyProviderResult(String(reserved.id), result, `submit:${reserved.id}`);
        const latest = await selectTransaction(refId);
        if (!latest) return json({ error: "transaction_persisted_lookup_failed", status: "UNKNOWN", ref_id: refId }, 503);
        if (lockedVoucher?.user_voucher_id) {
          await rpc("settle_voucher_for_order", {
            p_category: "PPOB",
            p_order_ref: refId,
            p_idempotency_key: `ppob-settle:${refId}`,
            p_user_id: uid,
            p_allow_missing: false,
          });
        }
        return json(responseFromTransaction(latest, {
          reused: false,
          saldoAkhir: persisted?.saldoAkhir ?? reserved.saldoAkhir ?? null,
          providerMessage: result.message,
          voucherDiscount: serverDiscount,
          userVoucherId: lockedVoucher?.user_voucher_id ?? null,
        }));
      } catch (ppobError) {
        if (lockedVoucher?.user_voucher_id) {
          await rpc("settle_voucher_for_order", {
            p_category: "PPOB",
            p_order_ref: refId,
            p_idempotency_key: `ppob-failure:${refId}`,
            p_user_id: uid,
            p_allow_missing: true,
          }).catch(() => undefined);
        }
        throw ppobError;
      }
    }

    if (action === "check_status") {
      const refId = text(data.ref_id, 180);
      if (!refId) return json({ error: "ref_id_required" }, 400);
      const tx = await selectTransaction(refId);
      if (!tx) return json({ error: "transaction_not_found" }, 404);
      const admin = await canViewOtherTransactions(request, auth.claims).catch(() => false);
      if (tx.user_id !== uid && !admin) return json({ error: "forbidden" }, 403);
      if (["SUCCEEDED", "FAILED", "REVERSED"].includes(text(tx.status, 40))) {
        await rpc("settle_voucher_for_order", {
          p_category: "PPOB", p_order_ref: refId, p_idempotency_key: `ppob-settle:${refId}`,
          p_user_id: uid, p_allow_missing: false,
        });
        return json(responseFromTransaction(tx, { reused: true }));
      }
      const result = await lookupDigiflazzTransaction(providerCredentials(), {
        buyerSkuCode: text(tx.sku, 100), customerNo: text(tx.customer_no, 100), refId,
      });
      const eventId = `status:${tx.id}:${await providerEventHash(result)}`;
      const persisted = await applyProviderResult(String(tx.id), result, eventId);
      const latest = await selectTransaction(refId);
      if (!latest) return json({ error: "transaction_lookup_failed" }, 503);
      if (["SUCCEEDED", "FAILED", "REVERSED"].includes(text(latest.status, 40).toUpperCase())) {
        await rpc("settle_voucher_for_order", {
          p_category: "PPOB", p_order_ref: refId, p_idempotency_key: `ppob-settle:${refId}`,
          p_user_id: uid, p_allow_missing: false,
        });
      }
      return json(responseFromTransaction(latest, { reused: true, saldoAkhir: persisted?.saldoAkhir ?? null }));
    }

    if (action === "deposit") {
      if (!await financeActor(request, auth.claims)) return json({ error: "forbidden" }, 403);
      const amount = safeInteger(data.amount);
      const bank = text(data.Bank, 100);
      const ownerName = text(data.owner_name, 150);
      if (amount === null || amount <= 0 || !bank || !ownerName) return json({ error: "invalid_deposit_input" }, 400);
      const requestId = text(data.request_id || data.requestId, 128);
      const idempotencyKey = /^[A-Za-z0-9_-]{16,128}$/.test(requestId)
        ? requestId
        : `dep-${(await sha256(JSON.stringify({ uid, amount, bank, ownerName }))).slice(0, 48)}`;
      const requestHash = await sha256(JSON.stringify({ uid, amount, bank, ownerName }));
      const begun = await rpc("begin_digiflazz_deposit", {
        p_admin_uid: uid, p_idempotency_key: idempotencyKey,
        p_request_hash: requestHash, p_amount: amount, p_bank: bank, p_owner_name: ownerName,
      });
      let providerResponse = (begun.provider_response && typeof begun.provider_response === "object")
        ? begun.provider_response as Json : null;
      let status = text(begun.status, 20);
      if (begun.reused !== true) {
        const { username, apiKey, baseUrl } = providerCredentials();
        const sign = createHash("md5").update(username + apiKey + "deposit", "utf8").digest("hex");
        try {
          const response = await fetch(`${baseUrl}/deposit`, {
            method: "POST", headers: { "content-type": "application/json" },
            body: JSON.stringify({ username, amount, Bank: bank, owner_name: ownerName, sign }),
          });
          if (!response.ok && response.status < 500) {
            status = "FAILED";
            providerResponse = { error: `provider_http_${response.status}` };
          } else if (response.status >= 500) {
            status = "UNKNOWN";
            providerResponse = { status: "UNKNOWN", message: "provider_result_unknown" };
          } else {
            const parsed = await response.json().catch(() => null);
            if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
              status = "UNKNOWN";
              providerResponse = { status: "UNKNOWN", message: "provider_invalid_response" };
            } else {
              status = "SUCCESS";
              providerResponse = parsed as Json;
            }
          }
        } catch (error) {
          status = "UNKNOWN";
          providerResponse = { status: "UNKNOWN", message: error instanceof Error ? error.message : "provider_result_unknown" };
        }
        const finished = await rpc("finish_digiflazz_deposit", {
          p_id: begun.id, p_status: status, p_provider_response: providerResponse ?? {},
        });
        providerResponse = finished.provider_response ?? providerResponse;
        status = text(finished.status, 20);
      } else if (status === "SUBMITTING") {
        status = "UNKNOWN";
        providerResponse = { status: "UNKNOWN", message: "deposit_submission_result_requires_manual_reconciliation" };
      }
      try {
        await commitWrites([createWrite("digiflazz_deposits", String(begun.id), {
          adminUid: uid, amount, bank, ownerName,
          response: providerResponse?.data ?? providerResponse ?? {},
          status, createdAt: new Date().toISOString(),
        })]);
      } catch {
        // SQL idempotency row remains authoritative; a later retry can repair the legacy read-model.
      }
      return json({ ...(providerResponse ?? {}), request_id: begun.id, status });
    }

    if (action === "check_deposit") {
      if (!await financeActor(request, auth.claims)) return json({ error: "forbidden" }, 403);
      const requestId = text(data.request_id || data.requestId, 36);
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(requestId)) {
        return json({ error: "deposit_request_id_required" }, 400);
      }
      const url = new URL(`${SUPABASE_URL}/rest/v1/digiflazz_deposit_requests`);
      url.searchParams.set("id", `eq.${requestId}`);
      url.searchParams.set("admin_uid", `eq.${uid}`);
      url.searchParams.set("select", "id,status,provider_response");
      url.searchParams.set("limit", "1");
      const response = await fetch(url, { headers: serviceHeaders() });
      const rows = await response.json().catch(() => null);
      if (!response.ok || !Array.isArray(rows)) return json({ error: "deposit_status_lookup_failed" }, 503);
      const row = rows[0] as Json | undefined;
      if (!row) return json({ error: "deposit_request_not_found" }, 404);
      const provider = row.provider_response && typeof row.provider_response === "object" ? row.provider_response as Json : {};
      return json({ ...provider, request_id: row.id, status: row.status });
    }

    return json({ error: "invalid_action" }, 400);
  } catch (error) {
    const message = error instanceof Error ? error.message : "ppob_request_failed";
    const errorCode = /^[a-z0-9_]{1,80}$/.test(message) ? message : "ppob_request_failed";
    console.error("[ppob] request failed", { action, stage, error_code: errorCode });
    const status = message.includes("not_found") ? 404
      : message.includes("insufficient") || message.includes("idempotency_conflict") ? 409
      : message.includes("pin_authorization") ? 401
      : message.includes("unavailable") || message.includes("not_active") ? 409
      : message.includes("credentials_missing") || message.includes("backend_not_configured") ? 503 : 400;
    return json({ error: errorCode }, status);
  }
});
