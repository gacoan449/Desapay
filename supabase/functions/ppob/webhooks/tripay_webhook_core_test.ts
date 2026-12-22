import { parseVerifiedTriPayEvent, verifyTriPayRawBody } from "./tripay_webhook_core.ts";

const encoder = new TextEncoder();
async function signature(raw: Uint8Array, key: string) {
  const cryptoKey = await crypto.subtle.importKey("raw", encoder.encode(key), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signed = new Uint8Array(await crypto.subtle.sign("HMAC", cryptoKey, raw.slice().buffer as ArrayBuffer));
  return Array.from(signed, (v) => v.toString(16).padStart(2, "0")).join("");
}

Deno.test("TriPay signature binds exact raw body bytes", async () => {
  const raw = encoder.encode('{"reference":"r1","merchant_ref":"m1","total_amount":10000,"status":"PAID"}');
  const sig = await signature(raw, "mock-private-key");
  if (!(await verifyTriPayRawBody(raw, sig, "mock-private-key"))) throw new Error("valid signature rejected");
  if (await verifyTriPayRawBody(encoder.encode('{"reference": "r1","merchant_ref":"m1","total_amount":10000,"status":"PAID"}'), sig, "mock-private-key")) {
    throw new Error("signature accepted after raw body changed");
  }
  if (await verifyTriPayRawBody(raw, "bad", "mock-private-key")) throw new Error("malformed signature accepted");
});

Deno.test("TriPay parser validates event, signature, references, amount and status", async () => {
  const raw = encoder.encode('{"reference":"r1","merchant_ref":"m1","total_amount":10000,"status":"PAID"}');
  const sig = await signature(raw, "mock-private-key");
  const event = await parseVerifiedTriPayEvent(raw, sig, "mock-private-key", "payment_status");
  if (event.reference !== "r1" || event.merchantRef !== "m1" || event.amount !== 10000 || event.status !== "PAID") {
    throw new Error("verified event mismatch");
  }
  for (const [body, eventName, key] of [
    [raw, "unknown", "mock-private-key"],
    [encoder.encode('{"reference":"r1","merchant_ref":"m1","total_amount":-1,"status":"PAID"}'), "payment_status", "mock-private-key"],
    [encoder.encode('{"reference":"r1","merchant_ref":"m1","total_amount":10000,"status":"SETTLED"}'), "payment_status", "mock-private-key"],
    [encoder.encode("not-json"), "payment_status", "mock-private-key"],
    [raw, "payment_status", "wrong-key"],
  ] as Array<[Uint8Array, string, string]>) {
    let rejected = false;
    try { await parseVerifiedTriPayEvent(body, await signature(body, key), key === "wrong-key" ? "mock-private-key" : key, eventName); }
    catch { rejected = true; }
    if (!rejected) throw new Error("invalid callback accepted");
  }
});
