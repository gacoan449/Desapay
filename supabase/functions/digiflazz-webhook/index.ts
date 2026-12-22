import { verifyDigiflazzWebhookSignature, digiflazzWebhookEventId, normalizeDigiflazzWebhookStatus } from "./digiflazz_webhook_core.ts";
import { createWrite, commitWrites } from "../_shared/firestore_rest.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const encoder = new TextEncoder();
type Json = Record<string, unknown>;
function json(body: Json, status = 200): Response {
  return Response.json(body, { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
}
function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}
async function selectTransaction(refId: string): Promise<Json | null> {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("backend_not_configured");
  const url = new URL(`${SUPABASE_URL}/rest/v1/wallet_provider_transactions`);
  url.searchParams.set("ref_id", `eq.${refId}`);
  url.searchParams.set("select", "*");
  url.searchParams.set("limit", "1");
  const response = await fetch(url, { headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}` } });
  const rows = await response.json().catch(() => null);
  if (!response.ok || !Array.isArray(rows)) throw new Error("transaction_lookup_failed");
  return rows[0] ?? null;
}
async function applyResult(tx: Json, eventId: string, raw: string, outcome: string, provider: Json) {
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/record_ppob_provider_result`, {
    method: "POST",
    headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}`, "content-type": "application/json" },
    body: JSON.stringify({
      p_transaction_id: tx.id, p_event_id: eventId, p_payload_hash: sha256(raw),
      p_outcome: outcome, p_provider_status: String(provider.status || ""),
      p_provider_reference: String(provider.ref_id || provider.reference || ""),
      p_message: String(provider.message || ""), p_response: provider,
    }),
  });
  const result = await response.json().catch(() => null);
  if (!response.ok) throw new Error("provider_event_persist_failed");
  return result;
}
async function notify(tx: Json, status: string) {
  if (status !== "SUCCEEDED" && status !== "FAILED") return;
  const isSuccess = status === "SUCCEEDED";
  const id = `ppob_${String(tx.id)}_${status.toLowerCase()}`;
  const sku = String(tx.product_name || tx.sku || "PPOB").slice(0, 100);
  try {
    await commitWrites([createWrite("notifikasi", id, {
      uid: tx.user_id,
      tipe: "transaksi",
      judul: isSuccess ? "Transaksi berhasil" : "Transaksi gagal",
      pesan: isSuccess ? `Transaksi ${sku} berhasil.` : "Transaksi gagal. Saldo yang ditahan telah dilepas.",
      status: isSuccess ? "sukses" : "gagal",
      transactionId: tx.ref_id,
      timestamp: new Date().toISOString(),
    })]);
  } catch {
    // Notification is a repairable read-model; the provider event is already durable.
  }
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const secret = Deno.env.get("DIGIFLAZZ_WEBHOOK_SECRET") || "";
  if (!secret) return json({ error: "webhook_not_configured" }, 503);
  const raw = await request.text();
  const received = request.headers.get("x-hub-signature") || "";
  if (!verifyDigiflazzWebhookSignature(raw, received, secret)) return json({ error: "invalid_signature" }, 401);

  let payload: Json;
  try {
    const parsed = JSON.parse(raw);
    payload = parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? (parsed.data && typeof parsed.data === "object" ? parsed.data : parsed) as Json
      : {};
  } catch { return json({ error: "invalid_json" }, 400); }
  const refId = typeof payload.ref_id === "string" ? payload.ref_id.trim() : "";
  if (!refId || refId.length > 180) return json({ error: "invalid_ref_id" }, 400);
  const tx = await selectTransaction(refId);
  if (!tx) return json({ error: "transaction_not_found" }, 404);
  const outcome = normalizeDigiflazzWebhookStatus(payload.status);
  const eventId = digiflazzWebhookEventId(refId, raw);
  try {
    const result = await applyResult(tx, eventId, raw, outcome, payload);
    if (result?.status) await notify(tx, String(result.status));
    return json({ success: true, duplicate: Boolean(result?.duplicate), status: result?.status ?? tx.status });
  } catch {
    return json({ error: "webhook_processing_failed" }, 503);
  }
});async function selectTransaction(refId: string): Promise<Json | null> {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("backend_not_configured");
  const url = new URL(`${SUPABASE_URL}/rest/v1/wallet_provider_transactions`);
  url.searchParams.set("ref_id", `eq.${refId}`);
  url.searchParams.set("select", "*");
  url.searchParams.set("limit", "1");
  const response = await fetch(url, { headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}` } });
  const rows = await response.json().catch(() => null);
  if (!response.ok || !Array.isArray(rows)) throw new Error("transaction_lookup_failed");
  return rows[0] ?? null;
}
async function applyResult(tx: Json, eventId: string, raw: string, outcome: string, provider: Json) {
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/record_ppob_provider_result`, {
    method: "POST",
    headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}`, "content-type": "application/json" },
    body: JSON.stringify({
      p_transaction_id: tx.id, p_event_id: eventId, p_payload_hash: sha256(raw),
      p_outcome: outcome, p_provider_status: String(provider.status || ""),
      p_provider_reference: String(provider.ref_id || provider.reference || ""),
      p_message: String(provider.message || ""), p_response: provider,
    }),
  });
  const result = await response.json().catch(() => null);
  if (!response.ok) throw new Error("provider_event_persist_failed");
  return result;
}
async function notify(tx: Json, status: string) {
  if (status !== "SUCCEEDED" && status !== "FAILED") return;
  const isSuccess = status === "SUCCEEDED";
  const id = `ppob_${String(tx.id)}_${status.toLowerCase()}`;
  const sku = String(tx.product_name || tx.sku || "PPOB").slice(0, 100);
  try {
    await commitWrites([createWrite("notifikasi", id, {
      uid: tx.user_id,
      tipe: "transaksi",
      judul: isSuccess ? "Transaksi berhasil" : "Transaksi gagal",
      pesan: isSuccess ? `Transaksi ${sku} berhasil.` : "Transaksi gagal. Saldo yang ditahan telah dilepas.",
      status: isSuccess ? "sukses" : "gagal",
      transactionId: tx.ref_id,
      timestamp: new Date().toISOString(),
    })]);
  } catch {
    // Notification is a repairable read-model; the provider event is already durable.
  }
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const secret = Deno.env.get("DIGIFLAZZ_WEBHOOK_SECRET") || "";
  if (!secret) return json({ error: "webhook_not_configured" }, 503);
  const raw = await request.text();
  const received = (request.headers.get("x-hub-signature") || "").replace(/^sha1=/i, "").trim().toLowerCase();
  const expected = createHmac("sha1", secret).update(raw, "utf8").digest("hex");
  if (!constantTimeEqual(expected, received)) return json({ error: "invalid_signature" }, 401);

  let payload: Json;
  try {
    const parsed = JSON.parse(raw);
    payload = parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? (parsed.data && typeof parsed.data === "object" ? parsed.data : parsed) as Json
      : {};
  } catch { return json({ error: "invalid_json" }, 400); }
  const refId = typeof payload.ref_id === "string" ? payload.ref_id.trim() : "";
  if (!refId || refId.length > 180) return json({ error: "invalid_ref_id" }, 400);
  const tx = await selectTransaction(refId);
  if (!tx) return json({ error: "transaction_not_found" }, 404);
  const outcome = normalizeStatus(payload.status);
  const digest = sha256(raw);
  const eventId = `digiflazz:${refId}:${digest}`;
  try {
    const result = await applyResult(tx, eventId, raw, outcome, payload);
    if (result?.status) await notify(tx, String(result.status));
    return json({ success: true, duplicate: Boolean(result?.duplicate), status: result?.status ?? tx.status });
  } catch {
    return json({ error: "webhook_processing_failed" }, 503);
  }
});
