import { normalizeTripayStatus, tripayEventId, verifyTripaySignature } from "./payment_webhook_core.ts";
import { sendFcm } from "../_shared/fcm.ts";
import { createAdminClient } from "../_shared/admin_client.ts";

const corsHeaders = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "content-type, x-callback-signature, x-callback-event",
  "access-control-allow-methods": "POST, OPTIONS",
};

function jsonResponse(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "content-type": "application/json" },
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return jsonResponse(405, { error: "method_not_allowed" });

  const webhookSecret = Deno.env.get("PAYMENT_WEBHOOK_SECRET");
  const firebaseServiceAccount = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
  if (!webhookSecret || !firebaseServiceAccount) {
    console.error("Webhook environment is incomplete");
    return jsonResponse(503, { error: "service_unavailable" });
  }

  const rawBody = await request.text();
  const signature = request.headers.get("x-callback-signature") || "";
  if (!await verifyTripaySignature(rawBody, signature, webhookSecret)) {
    return jsonResponse(401, { error: "invalid_signature" });
  }

  let payload: Record<string, unknown>;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return jsonResponse(400, { error: "invalid_json" });
  }
  // TriPay uses a stable event label, not a unique event ID. Derive our
  // idempotency key from the signed transaction fields instead.
  if ((request.headers.get("x-callback-event") || "").toLowerCase() !== "payment_status") {
    return jsonResponse(400, { error: "invalid_callback_event" });
  }
  const providerRef = String(payload.merchant_ref || "").trim();
  const tripayReference = String(payload.reference || "").trim();
  const status = normalizeTripayStatus(payload.status);
  const totalAmount = Number(payload.total_amount);
  if (!providerRef || providerRef.length > 128 || !tripayReference || tripayReference.length > 128 || !status || !Number.isSafeInteger(totalAmount) || totalAmount <= 0) {
    return jsonResponse(400, { error: "invalid_callback_fields" });
  }
  const eventId = await tripayEventId(payload);
