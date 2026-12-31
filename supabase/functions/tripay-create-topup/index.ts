import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { createAdminClient } from "../_shared/admin_client.ts";
import { bootstrapLegacyWalletAccount } from "../_shared/legacy_wallet_bootstrap.ts";

const FIREBASE_PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const encoder = new TextEncoder();

function json(body: unknown, status = 200): Response {
  return Response.json(body, {
    status,
    headers: { "cache-control": "no-store", "access-control-allow-origin": "*",
      "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
      "access-control-allow-methods": "POST, OPTIONS" },
  });
}
function baseUrl(): string {
  const mode = (Deno.env.get("TRIPAY_MODE") || "sandbox").trim().toLowerCase();
  if (mode !== "sandbox" && mode !== "production") throw new Error("invalid_tripay_mode");
  return mode === "sandbox" ? "https://tripay.co.id/api-sandbox" : "https://tripay.co.id/api";
}
function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (v) => v.toString(16).padStart(2, "0")).join("");
}
async function hmac(message: string, secret: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return hex(new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(message))));
}
function asInt(value: unknown, fallback = 0): number {
  const n = typeof value === "number" ? value : Number(value);
  return Number.isSafeInteger(n) ? n : fallback;
}
function normalizedStatus(value: unknown): string {
  const s = String(value || "UNPAID").toUpperCase();
  if (["PAID", "SUCCESS", "SUCCEEDED", "SETTLED"].includes(s)) return "SUCCESS";
  if (["EXPIRED", "FAILED", "CANCELLED", "CANCELED"].includes(s)) return "FAILED";
  if (["UNPAID", "PENDING", "WAITING"].includes(s)) return "PENDING";
  if (s === "PROCESSING") return "PROCESSING";
  return "PENDING";
}
function invoiceJson(row: Record<string, unknown>) {
  return {
    success: true, message: "Invoice berhasil disiapkan.",
    reference: row.provider_sn ?? null, merchant_ref: row.provider_ref,
    payment_method: row.payment_name ?? row.payment_method,
    payment_method_code: row.payment_method, payment_code: row.payment_code,
    pay_code: row.payment_code, checkout_url: row.checkout_url,
    qr_url: row.qr_url, qr_string: row.qr_string,
    amount: row.amount, total_amount: row.total_amount ?? row.amount,
    fee_merchant: row.fee_merchant ?? 0, fee_customer: row.fee_customer ?? 0,
    status: row.status, expired_time: row.expired_time,
    invoice_state: row.invoice_state,
  };
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return json({ success: true });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const auth = await firebaseAuthGate(request, FIREBASE_PROJECT_ID);
  if (auth.response || !auth.claims) return json({ error: "Sesi login tidak valid. Silakan login kembali." }, 401);
  const uid = String(auth.claims.sub || "");
  if (!uid) return json({ error: "UID pengguna tidak valid." }, 401);

  let body: Record<string, unknown>;
  try {
    const value = await request.json();
    if (!value || typeof value !== "object" || Array.isArray(value)) return json({ error: "Format permintaan tidak valid." }, 400);
    body = value as Record<string, unknown>;
  } catch { return json({ error: "Format permintaan tidak valid." }, 400); }

  let db: ReturnType<typeof createAdminClient>;
  try {
    await bootstrapLegacyWalletAccount(uid);
    db = createAdminClient();
  } catch (error) {
    console.error("Wallet bootstrap failed", error instanceof Error ? error.message : "unknown");
    return json({ error: "Dompet belum siap. Silakan coba lagi atau hubungi admin." }, 503);
  }

  // Authenticated status refresh. A paid status is settled only through the
  // existing idempotent record_payment_callback RPC, never by direct balance writes.
  if (body.action === "status") {
    const merchantRef = String(body.merchant_ref || "").trim();
    if (!merchantRef || merchantRef.length > 128) return json({ error: "Referensi invoice tidak valid." }, 400);
    const { data: row, error } = await db.from("transactions").select("*")
      .eq("user_id", uid).eq("provider_ref", merchantRef).maybeSingle();
    if (error) return json({ error: "Status invoice belum dapat dimuat." }, 503);
    if (!row) return json({ error: "Invoice tidak ditemukan." }, 404);

    if (row.status === "PENDING" || row.status === "PROCESSING") {
      const apiKey = Deno.env.get("TRIPAY_API_KEY") || "";
      const tripayRef = String(row.provider_sn || "");
      if (apiKey && tripayRef) {
        try {
          const url = new URL(`${baseUrl()}/transaction/detail`);
          url.searchParams.set("reference", tripayRef);
          const response = await fetch(url, { headers: { authorization: `Bearer ${apiKey}`, accept: "application/json" },
            signal: AbortSignal.timeout(15000) });
          const payload = await response.json().catch(() => null);
          if (response.ok && payload?.success === true && payload.data) {
            const data = payload.data as Record<string, unknown>;
            if (String(data.reference || "") !== tripayRef ||
                String(data.merchant_ref || "") !== merchantRef ||
                Number(data.amount) !== Number(row.amount)) {
              console.error("TriPay detail does not match stored invoice");
              return json(invoiceJson(row));
            }
            const status = normalizedStatus(data.status);
            const digest = await crypto.subtle.digest("SHA-256",
              encoder.encode(`status|${tripayRef}|${status}|${String(data.paid_at || "")}`));
            const eventId = `tripay_status_${hex(new Uint8Array(digest))}`;
            const { error: settleError } = await db.rpc("record_payment_callback", {
              p_provider_ref: merchantRef, p_event_id: eventId, p_status: status,
              p_message: String(data.note || data.status || "").slice(0, 500),
              p_sn: tripayRef, p_amount: Number(row.amount),
            });
            if (settleError) console.error("Tripay status settlement failed", settleError.code);
          }
        } catch (error) {
          console.error("Tripay status refresh failed", error instanceof Error ? error.message : "unknown");
        }
      }
    }
    const { data: refreshed, error: readError } = await db.from("transactions").select("*")
      .eq("user_id", uid).eq("provider_ref", merchantRef).single();
    if (readError) return json({ error: "Status invoice belum dapat dimuat." }, 503);
    return json(invoiceJson(refreshed));
  }

  const method = String(body.method || "").trim().toUpperCase();
  const amount = asInt(body.amount, -1);
  const idempotencyKey = String(body.idempotency_key || "").trim();
  const minAmount = asInt(Deno.env.get("TRIPAY_MIN_AMOUNT"), 10000);
  const maxAmount = asInt(Deno.env.get("TRIPAY_MAX_AMOUNT"), 10000000);
  if (!method || !/^[A-Z0-9_]{2,32}$/.test(method)) return json({ error: "Metode pembayaran tidak valid." }, 400);
  if (!Number.isSafeInteger(amount) || amount < minAmount || amount > maxAmount) {
    return json({ error: `Nominal top up harus antara Rp ${minAmount.toLocaleString("id-ID")} dan Rp ${maxAmount.toLocaleString("id-ID")}.` }, 400);
  }
  if (!/^[A-Za-z0-9_-]{16,100}$/.test(idempotencyKey)) return json({ error: "Kunci permintaan tidak valid. Silakan ulangi." }, 400);

  const apiKey = Deno.env.get("TRIPAY_API_KEY") || "";
  const privateKey = Deno.env.get("TRIPAY_PRIVATE_KEY") || "";
  const merchantCode = Deno.env.get("TRIPAY_MERCHANT_CODE") || "";
  if (!apiKey || !privateKey || !merchantCode) return json({ error: "Konfigurasi Tripay belum lengkap. Hubungi admin." }, 503);

  // Reuse a previous invoice for the same user/request key. A conditional
  // NEW -> CREATING update ensures only one concurrent request calls Tripay.
  const merchantRef = `DPY${crypto.randomUUID().replaceAll("-", "").slice(0, 24).toUpperCase()}`;
  let { data: row, error: insertError } = await db.from("transactions").insert({
    user_id: uid, provider_ref: merchantRef, amount, status: "PENDING",
    idempotency_key: idempotencyKey, invoice_state: "NEW", payment_method: method,
  }).select("*").maybeSingle();

  if (insertError) {
    if (insertError.code !== "23505") {
      console.error("Topup row insert failed", insertError.code);
      return json({ error: "Gagal menyiapkan transaksi top up." }, 503);
    }
    const existing = await db.from("transactions").select("*")
      .eq("user_id", uid).eq("idempotency_key", idempotencyKey).maybeSingle();
    if (existing.error || !existing.data) return json({ error: "Permintaan top up sedang diproses. Coba perbarui status." }, 409);
    row = existing.data;
    if (Number(row.amount) !== amount || String(row.payment_method || "").toUpperCase() !== method) {
      return json({ error: "Kunci idempotensi sudah digunakan untuk nominal atau metode lain." }, 409);
    }
    if (row.invoice_state === "READY") return json(invoiceJson(row));
    if (row.invoice_state === "CREATING" || row.invoice_state === "NEW") {
      const claimed = await db.from("transactions").update({ invoice_state: "CREATING" })
        .eq("id", row.id).eq("invoice_state", "NEW").select("*").maybeSingle();
      if (!claimed.data) return json({ error: "Invoice sedang dibuat. Tekan perbarui beberapa saat lagi.", merchant_ref: row.provider_ref }, 202);
      row = claimed.data;
    } else {
      return json({ error: "Pembuatan invoice sebelumnya gagal. Silakan buat permintaan top up baru." }, 409);
    }
  } else {
    const claimed = await db.from("transactions").update({ invoice_state: "CREATING" })
      .eq("id", row.id).eq("invoice_state", "NEW").select("*").single();
    if (claimed.error || !claimed.data) return json({ error: "Invoice sedang disiapkan. Coba lagi sebentar." }, 202);
    row = claimed.data;
  }

  try {
    const channelResponse = await fetch(`${baseUrl()}/merchant/payment-channel`, {
      headers: { authorization: `Bearer ${apiKey}`, accept: "application/json" },
      signal: AbortSignal.timeout(15000),
    });
    const channelPayload = await channelResponse.json().catch(() => null);
    const channel = Array.isArray(channelPayload?.data)
      ? channelPayload.data.find((item: Record<string, unknown>) => String(item.code || "").toUpperCase() === method && (item.active === true || item.active === 1 || item.active === "1"))
      : null;
    if (!channelResponse.ok || !channel) {
      await db.from("transactions").update({ invoice_state: "FAILED", provider_message: "payment_channel_unavailable" }).eq("id", row.id);
      return json({ error: "Metode pembayaran sedang tidak aktif. Pilih kanal lain." }, 422);
    }

    const channelMin = asInt(channel.minimum_amount, minAmount);
    const channelMax = asInt(channel.maximum_amount, maxAmount);
    if (amount < channelMin || amount > channelMax) {
      await db.from("transactions").update({ invoice_state: "FAILED", provider_message: "amount_outside_channel_limits" }).eq("id", row.id);
      return json({ error: `Nominal untuk kanal ini harus antara Rp ${channelMin.toLocaleString("id-ID")} dan Rp ${channelMax.toLocaleString("id-ID")}.` }, 422);
    }
    const customerEmail = String(auth.claims.email || "").trim();
    if (!customerEmail || !customerEmail.includes("@")) {
      await db.from("transactions").update({ invoice_state: "FAILED", provider_message: "customer_email_required" }).eq("id", row.id);
      return json({ error: "Email akun belum tersedia. Lengkapi email akun sebelum top up." }, 422);
    }
    const signature = await hmac(`${merchantCode}${row.provider_ref}${amount}`, privateKey);
    const callbackUrl = Deno.env.get("TRIPAY_CALLBACK_URL") ||
      `${Deno.env.get("SUPABASE_URL")}/functions/v1/payment-webhook`;
    const response = await fetch(`${baseUrl()}/transaction/create`, {
      method: "POST",
      headers: { authorization: `Bearer ${apiKey}`, "content-type": "application/json", accept: "application/json" },
      body: JSON.stringify({
        method, merchant_ref: row.provider_ref, amount,
        customer_name: String(auth.claims.name || "Pelanggan DesaPay").slice(0, 100),
        customer_email: customerEmail,
        order_items: [{ sku: "DESAPAY-TOPUP", name: "Top Up Saldo DesaPay", price: amount, quantity: 1 }],
        callback_url: callbackUrl, expired_time: Math.floor(Date.now() / 1000) + 86400,
        signature,
      }),
      signal: AbortSignal.timeout(25000),
    });
    const payload = await response.json().catch(() => null);
    if (!response.ok || payload?.success !== true || !payload?.data?.reference) {
      const message = String(payload?.message || "Tripay menolak pembuatan invoice.").slice(0, 300);
      await db.from("transactions").update({ invoice_state: "FAILED", provider_message: message }).eq("id", row.id);
      return json({ error: message }, 502);
    }
    const data = payload.data as Record<string, unknown>;
    const update = await db.from("transactions").update({
      invoice_state: "READY", provider_sn: String(data.reference),
      payment_name: String(data.payment_name || channel.name || method),
      payment_code: data.pay_code == null ? null : String(data.pay_code),
      checkout_url: data.checkout_url == null ? null : String(data.checkout_url),
      qr_url: data.qr_url == null ? null : String(data.qr_url),
      qr_string: data.qr_string == null ? null : String(data.qr_string),
      total_amount: asInt(data.total_amount, amount),
      fee_merchant: asInt(data.fee_merchant, 0),
      fee_customer: asInt(data.fee_customer, 0),
      expired_time: asInt(data.expired_time, 0),
    }).eq("id", row.id).eq("invoice_state", "CREATING").select("*").single();
    if (update.error || !update.data) {
      console.error("Invoice persistence failed", update.error?.code);
      return json({ error: "Invoice dibuat tetapi gagal disimpan. Hubungi admin dengan referensi merchant." , merchant_ref: row.provider_ref }, 503);
    }
    return json(invoiceJson(update.data));
  } catch (error) {
    console.error("Tripay invoice request failed", error instanceof Error ? error.message : "unknown");
    await db.from("transactions").update({ invoice_state: "FAILED", provider_message: "tripay_request_failed" }).eq("id", row.id);
    return json({ error: "Tidak dapat menghubungi Tripay. Coba beberapa saat lagi." }, 502);
  }
});
