export type TriPayPaymentEvent = {
  reference: string;
  merchant_ref: string;
  status: string;
  amount: number;
  [key: string]: unknown;
};

export type VerifiedTriPayEvent = {
  event: "payment_status";
  reference: string;
  merchantRef: string;
  status: "PAID" | "UNPAID" | "EXPIRED" | "FAILED" | "REFUND";
  amount: number;
  rawBodySha256: string;
};

/** Verify HMAC-SHA256 over the exact raw request bytes, not re-serialized JSON. */
export async function verifyTriPayRawBody(
  rawBody: Uint8Array,
  signature: string,
  privateKey: string,
): Promise<boolean> {
  if (!rawBody.length || !privateKey || !/^[a-f0-9]{64}$/i.test(signature.trim())) return false;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(privateKey),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const expected = new Uint8Array(await crypto.subtle.sign("HMAC", key, rawBody.slice().buffer as ArrayBuffer));
  const received = Uint8Array.from(signature.trim().match(/.{2}/g)!, (v) => Number.parseInt(v, 16));
  if (received.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= expected[i] ^ received[i];
  return diff === 0;
}

export async function parseVerifiedTriPayEvent(
  rawBody: Uint8Array,
  signature: string,
  privateKey: string,
  callbackEvent: string,
): Promise<VerifiedTriPayEvent> {
  if (callbackEvent.trim().toLowerCase() !== "payment_status") {
    throw new Error("unsupported_callback_event");
  }
  if (!(await verifyTriPayRawBody(rawBody, signature, privateKey))) {
    throw new Error("invalid_callback_signature");
  }
  let value: unknown;
  try {
    value = JSON.parse(new TextDecoder().decode(rawBody));
  } catch {
    throw new Error("invalid_callback_json");
  }
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("invalid_callback_payload");
  const data = value as Record<string, unknown>;
  const reference = typeof data.reference === "string" ? data.reference.trim() : "";
  const merchantRef = typeof data.merchant_ref === "string" ? data.merchant_ref.trim() : "";
  const amount = data.total_amount;
  const status = typeof data.status === "string" ? data.status.trim().toUpperCase() : "";
  if (!reference || !merchantRef || reference.length > 180 || merchantRef.length > 180) {
    throw new Error("invalid_callback_reference");
  }
  if (!Number.isSafeInteger(amount) || (amount as number) <= 0) throw new Error("invalid_callback_amount");
  if (!["PAID", "UNPAID", "EXPIRED", "FAILED", "REFUND"].includes(status)) {
    throw new Error("unsupported_payment_status");
  }
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", rawBody.slice().buffer as ArrayBuffer));
  const rawBodySha256 = Array.from(digest, (v) => v.toString(16).padStart(2, "0")).join("");
  return {
    event: "payment_status",
    reference,
    merchantRef,
    status: status as VerifiedTriPayEvent["status"],
    amount: amount as number,
    rawBodySha256,
  };
}
