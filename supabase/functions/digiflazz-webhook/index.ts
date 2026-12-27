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
  const supplierPrice = Number(data.price);
  const sellingPrice = Number(data.selling_price);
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

  // Prefer the authoritative PPOB ledger path (wallet_provider_transactions) so
  // Digiflazz callbacks settle the reserved PPOB purchase instead of hitting
  // the legacy TriPay top-up RPC (record_payment_callback).
  const { data: ppobTx, error: ppobLookupError } = await supabase
    .from("wallet_provider_transactions")
    .select("id, user_id, ref_id, status")
    .eq("ref_id", providerRef)
    .maybeSingle();

  if (ppobLookupError) {
    return Response.json({ error: "lookup_failed" }, { status: 500 });
  }

  if (ppobTx) {
    const payloadHash = toHex(new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(rawBody)),
    ));
    const outcome = status === "PROCESSING" ? "PENDING" : status;
    const { data: ppobResult, error: ppobRpcError } = await supabase.rpc(
      "record_ppob_provider_result",
      {
        p_transaction_id: ppobTx.id,
        p_event_id: eventId,
        p_payload_hash: payloadHash,
        p_outcome: outcome,
        p_provider_status: String(data.status || "").slice(0, 80),
        p_provider_reference: sn || providerRef,
        p_message: message,
        p_response: data,
      },
    );
    if (ppobRpcError) {
      return Response.json({ error: "callback_persist_failed" }, { status: 500 });
    }
    // Aman diulang: fungsi SQL hanya bertindak bila status order sudah final.
    // Gagal = 500 supaya Digiflazz mengirim ulang callback.
    const { data: settled, error: settleError } = await supabase.rpc("settle_voucher_for_order", {
      p_category: "PPOB",
      p_order_ref: providerRef,
      p_idempotency_key: `ppob-settle:${providerRef}`,
      p_user_id: ppobTx.user_id,
      p_allow_missing: false,
    });
    if (settleError || settled?.ok !== true) {
      console.error("Voucher settlement failed", settleError?.code ?? settled?.error_code);
      return Response.json({ error: "voucher_settlement_failed" }, { status: 500 });
    }
    if (ppobResult?.duplicate || ppobResult?.ignoredTerminal) {
      return Response.json({
        success: true,
        duplicate: Boolean(ppobResult?.duplicate),
        ignoredTerminal: Boolean(ppobResult?.ignoredTerminal),
        status: ppobResult?.status ?? ppobTx.status,
      });
    }
    return Response.json({ success: true, status: ppobResult?.status ?? outcome });
  }

  // Legacy public.transactions fallback (kept only for historical rows).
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

  // Digiflazz `data.price` is the supplier deposit cost, whereas `data.selling_price`
  // is the customer-facing price. Only validate against `txRow.amount` using
  // `selling_price` when provided; otherwise log anomalies where supplier cost
  // exceeds customer amount and fall back to the stored transaction amount.
  if (Number.isSafeInteger(supplierPrice) && supplierPrice > Number(txRow.amount)) {
    console.warn("Digiflazz supplier price exceeds stored transaction amount", {
      providerRef,
      supplierPrice,
      expectedAmount: Number(txRow.amount),
    });
  }
  const callbackAmount = Number.isSafeInteger(sellingPrice) && sellingPrice > 0
    ? sellingPrice
    : Number(txRow.amount);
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
  if (!rpcResult?.found) {
    return Response.json({ error: "transaction_not_found" }, { status: 404 });
  }
  if (rpcResult.amountMismatch) {
    return Response.json({ error: "callback_amount_mismatch" }, { status: 409 });
  }
  if (rpcResult.eventCollision) {
    return Response.json({ error: "event_id_collision" }, { status: 409 });
  }
  if (!rpcResult.changed) {
    return Response.json({
      success: true,
      duplicate: Boolean(rpcResult.duplicate),
      ignoredTerminal: Boolean(rpcResult.ignoredTerminal),
    });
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
