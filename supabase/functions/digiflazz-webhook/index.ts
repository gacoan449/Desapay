import { createAdminClient } from "../_shared/admin_client.ts";
import { sendFcmPayload } from "../_shared/fcm.ts";

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes, (value) => value.toString(16).padStart(2, "0")).join("");
}

function constantTimeEqual(left: string, right: string): boolean {
  if (left.length !== right.length) return false;
  let mismatch = 0;
  for (let i = 0; i < left.length; i++) mismatch |= left.charCodeAt(i) ^ right.charCodeAt(i);
  return mismatch === 0;
}

async function verifyHmacSha1(rawBody: string, supplied: string, secret: string): Promise<boolean> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-1" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(rawBody));
  const received = supplied.replace(/^sha1=/i, "").trim().toLowerCase();
  return constantTimeEqual(toHex(new Uint8Array(sig)), received);
}

function normalizeDigiflazzStatus(raw: unknown): "PENDING" | "PROCESSING" | "SUCCESS" | "FAILED" | null {
  const s = String(raw || "").trim().toUpperCase();
  if (["PENDING"].includes(s)) return "PENDING";
  if (["PROCESSING", "IN_PROGRESS"].includes(s)) return "PROCESSING";
  if (["SUKSES", "SUCCESS"].includes(s)) return "SUCCESS";
  if (["GAGAL", "FAILED", "FAIL"].includes(s)) return "FAILED";
  return null;
}

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return Response.json({ error: "method_not_allowed" }, { status: 405 });
  }

  const secret = Deno.env.get("DIGIFLAZZ_WEBHOOK_SECRET") || "";
  if (!secret) {
    // Fail-closed until real Digiflazz webhook secret is configured.
    return Response.json({ error: "service_unavailable" }, { status: 503 });
  }

  const rawBody = await request.text();
  const signature = request.headers.get("x-hub-signature") || "";
  if (!signature || !(await verifyHmacSha1(rawBody, signature, secret))) {
    return Response.json({ error: "invalid_signature" }, { status: 401 });
  }

  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(rawBody);
  } catch {
    return Response.json({ error: "invalid_json" }, { status: 400 });
  }

  const data = (parsed.data && typeof parsed.data === "object"
    ? parsed.data
    : parsed) as Record<string, unknown>;

  const providerRef = String(data.ref_id || "").trim();
  const status = normalizeDigiflazzStatus(data.status);
  const price = Number(data.price);
  const message = String(data.message || "").slice(0, 500);
  const sn = String(data.sn || "").slice(0, 180);

  if (!providerRef || providerRef.length > 128 || !status) {
    return Response.json({ error: "invalid_payload" }, { status: 400 });
  }

  const eventDigest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(`digiflazz\n${providerRef}\n${status}\n${sn}\n${message}`),
  );
  const eventId = `dgf_${toHex(new Uint8Array(eventDigest))}`;

  let supabase: ReturnType<typeof createAdminClient>;
  try {
    supabase = createAdminClient();
  } catch {
    return Response.json({ error: "service_unavailable" }, { status: 503 });
  }

  const { data: txRow, error: lookupError } = await supabase
    .from("transactions")
    .select("id, user_id, amount, status")
    .eq("provider_ref", providerRef)
    .maybeSingle();

  if (lookupError) {
    return Response.json({ error: "lookup_failed" }, { status: 500 });
  }
  if (!txRow) {
    return Response.json({ error: "transaction_not_found" }, { status: 404 });
  }

  const callbackAmount = Number.isSafeInteger(price) && price > 0 ? price : Number(txRow.amount);
  const { data: rpcResult, error: rpcError } = await supabase.rpc("record_payment_callback", {
    p_provider_ref: providerRef,
    p_event_id: eventId,
    p_status: status,
    p_message: message,
    p_sn: sn,
    p_amount: callbackAmount,
  });

  if (rpcError) {
    return Response.json({ error: "callback_persist_failed" }, { status: 500 });
  }
  if (!rpcResult?.changed) {
    return Response.json({ success: true, duplicate: Boolean(rpcResult?.duplicate) });
  }

  const title = status === "SUCCESS"
    ? "Transaksi PPOB berhasil"
    : status === "FAILED"
      ? "Transaksi PPOB gagal"
      : "Status transaksi diperbarui";
  const body = status === "SUCCESS"
    ? `Transaksi ${providerRef} berhasil diproses.${sn ? ` SN: ${sn}` : ""}`
    : status === "FAILED"
      ? `Transaksi ${providerRef} gagal. Periksa riwayat untuk status pengembalian dana.`
      : `Status transaksi ${providerRef} kini ${status}.`;

  // Persist directly to unified app_notifications (replaces Firebase bridgeTransactionNotification).
  await supabase.from("app_notifications").insert({
    audience: "user",
    target_uid: String(rpcResult.userId),
    category: "transaksi",
    title,
    body,
    status: status === "SUCCESS" ? "sukses" : status === "FAILED" ? "gagal" : "info",
    route_target: `tx:${String(rpcResult.transactionId)}`,
    idempotency_key: `dgf_notif:${eventId}`,
    created_by: "digiflazz_webhook",
  });

  const firebaseServiceAccount = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "";
  if (firebaseServiceAccount) {
    const { data: devices } = await supabase
      .from("push_tokens")
      .select("token")
      .eq("user_id", rpcResult.userId)
      .limit(20);

    await Promise.all((devices || []).map(async ({ token }) => {
      try {
        const res = await sendFcmPayload(firebaseServiceAccount, token, title, body, {
          type: "transaksi",
          transactionId: String(rpcResult.transactionId),
        });
        if (res.unregistered) {
          await supabase.from("push_tokens").delete().eq("token", token).eq("user_id", rpcResult.userId);
        }
      } catch {
        // Best-effort push; transaction state & inbox row are already persisted.
      }
    }));
  }

  return Response.json({ success: true, status });
});
