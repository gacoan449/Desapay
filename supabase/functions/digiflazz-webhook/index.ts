import { createHash } from "node:crypto";
import { verifyDigiflazzWebhookSignature, digiflazzWebhookEventId, normalizeDigiflazzWebhookStatus } from "./digiflazz_webhook_core.ts";
import { sendFcmPayload } from "../_shared/fcm.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
type Json = Record<string, unknown>;

function json(body: Json, status = 200): Response {
  return Response.json(body, { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
}
function headers(): HeadersInit {
  return { apikey: SERVICE_KEY, authorization: "Bearer " + SERVICE_KEY, "content-type": "application/json" };
}
async function selectTransaction(refId: string): Promise<Json | null> {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("backend_not_configured");
  const url = new URL(SUPABASE_URL + "/rest/v1/wallet_provider_transactions");
  url.searchParams.set("ref_id", "eq." + refId);
  url.searchParams.set("select", "*");
  url.searchParams.set("limit", "1");
  const response = await fetch(url, { headers: headers() });
  const rows = await response.json().catch(() => null);
  if (!response.ok || !Array.isArray(rows)) throw new Error("transaction_lookup_failed");
  return rows[0] ?? null;
}
async function applyResult(tx: Json, eventId: string, raw: string, outcome: string, provider: Json) {
  const response = await fetch(SUPABASE_URL + "/rest/v1/rpc/record_ppob_provider_result", {
    method: "POST",
    headers: headers(),
    body: JSON.stringify({
      p_transaction_id: tx.id,
      p_event_id: eventId,
      p_payload_hash: createHash("sha256").update(raw, "utf8").digest("hex"),
      p_outcome: outcome,
      p_provider_status: String(provider.status || ""),
      p_provider_reference: String(provider.ref_id || provider.reference || ""),
      p_message: String(provider.message || ""),
      p_response: provider,
    }),
  });
  const result = await response.json().catch(() => null);
  if (!response.ok) throw new Error("provider_event_persist_failed");
  return result;
}

// The SQL transition trigger creates the durable inbox notification in the
// same transaction as the wallet ledger/status update. Push is best-effort.
async function deliverPush(tx: Json, status: string): Promise<void> {
  if (status !== "SUCCEEDED" && status !== "FAILED") return;
  const key = "ppob_" + String(tx.id) + "_" + status.toLowerCase();
  const query = new URL(SUPABASE_URL + "/rest/v1/app_notifications");
  query.searchParams.set("idempotency_key", "eq." + key);
  query.searchParams.set("select", "id,title,body");
  query.searchParams.set("limit", "1");
  const lookup = await fetch(query, { headers: headers() });
  const rows = await lookup.json().catch(() => null);
  if (!lookup.ok || !Array.isArray(rows) || !rows[0]) return;
  const notification = rows[0] as Json;

  const prior = new URL(SUPABASE_URL + "/rest/v1/notification_deliveries");
  prior.searchParams.set("notification_id", "eq." + String(notification.id));
  prior.searchParams.set("select", "id");
  prior.searchParams.set("limit", "1");
  const priorResponse = await fetch(prior, { headers: headers() });
  const priorRows = await priorResponse.json().catch(() => null);
  if (priorResponse.ok && Array.isArray(priorRows) && priorRows.length) return;

  let sent = 0;
  let failed = 0;
  const serviceAccount = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "";
  if (!serviceAccount) {
    failed = 1;
  } else {
    const tokenUrl = new URL(SUPABASE_URL + "/rest/v1/push_tokens");
    tokenUrl.searchParams.set("user_id", "eq." + String(tx.user_id));
    tokenUrl.searchParams.set("select", "token");
    const tokenResponse = await fetch(tokenUrl, { headers: headers() });
    const tokens = await tokenResponse.json().catch(() => null);
    if (tokenResponse.ok && Array.isArray(tokens)) {
      for (const row of tokens as Json[]) {
        if (typeof row.token !== "string") continue;
        try {
          const result = await sendFcmPayload(
            serviceAccount, row.token,
            String(notification.title || "Status transaksi"),
            String(notification.body || "Status transaksi Anda berubah."),
            { type: "transaksi", category: "transaksi", notificationId: String(notification.id), route: "transactions" },
          );
          if (result.ok) sent++; else failed++;
        } catch { failed++; }
      }
    } else {
      failed++;
    }
  }
  await fetch(SUPABASE_URL + "/rest/v1/notification_deliveries?on_conflict=notification_id", {
    method: "POST",
    headers: { ...headers(), Prefer: "resolution=ignore-duplicates" },
    body: JSON.stringify({
      notification_id: notification.id, push_requested: true,
      sent_count: sent, failed_count: failed, pruned_tokens: 0,
    }),
  }).catch(() => undefined);
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const secret = Deno.env.get("DIGIFLAZZ_WEBHOOK_SECRET") || "";
  // Fail closed when the webhook secret is absent.
  if (!secret) return json({ error: "webhook_not_configured" }, 503);
  const raw = await request.text();
  const signature = request.headers.get("x-hub-signature") || "";
  if (!verifyDigiflazzWebhookSignature(raw, signature, secret)) return json({ error: "invalid_signature" }, 401);

  let payload: Json;
  try {
    const parsed = JSON.parse(raw);
    payload = parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? (parsed.data && typeof parsed.data === "object" ? parsed.data : parsed) as Json
      : {};
  } catch { return json({ error: "invalid_json" }, 400); }
  const refId = typeof payload.ref_id === "string" ? payload.ref_id.trim() : "";
  if (!refId || refId.length > 180) return json({ error: "invalid_ref_id" }, 400);
  try {
    const tx = await selectTransaction(refId);
    if (!tx) return json({ error: "transaction_not_found" }, 404);
    const outcome = normalizeDigiflazzWebhookStatus(payload.status);
    const eventId = digiflazzWebhookEventId(refId, raw);
    const result = await applyResult(tx, eventId, raw, outcome, payload);
    if (result?.status) {
      try { await deliverPush(tx, String(result.status)); } catch {
        // Push is best-effort; durable inbox + ledger are already committed.
      }
    }
    return json({ success: true, duplicate: Boolean(result?.duplicate), status: result?.status ?? tx.status });
  } catch {
    return json({ error: "webhook_processing_failed" }, 503);
  }
});
