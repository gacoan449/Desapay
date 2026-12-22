import { digiflazzWebhookEventId, normalizeDigiflazzWebhookStatus, verifyDigiflazzWebhookSignature } from "./digiflazz_webhook_core.ts";
import { createHmac } from "node:crypto";

Deno.test("Digiflazz webhook validates raw-body HMAC SHA1", () => {
  const raw = '{"data":{"ref_id":"dp-user123-req0001","status":"Sukses"}}';
  const secret = "test-secret";
  const signature = createHmac("sha1", secret).update(raw, "utf8").digest("hex");
  if (!verifyDigiflazzWebhookSignature(raw, `sha1=${signature}`, secret)) throw new Error("valid signature rejected");
  if (verifyDigiflazzWebhookSignature(raw + " ", `sha1=${signature}`, secret)) throw new Error("tampered raw body accepted");
  if (verifyDigiflazzWebhookSignature(raw, "sha1=0000000000000000000000000000000000000000", secret)) throw new Error("invalid signature accepted");
});
Deno.test("same signed payload has one deterministic replay key", () => {
  const raw = '{"ref_id":"r1","status":"Sukses"}';
  if (digiflazzWebhookEventId("r1", raw) !== digiflazzWebhookEventId("r1", raw)) throw new Error("event key is unstable");
  if (digiflazzWebhookEventId("r1", raw) === digiflazzWebhookEventId("r1", raw + " ")) throw new Error("changed payload reused event key");
});
Deno.test("provider statuses normalize without guessing success", () => {
  if (normalizeDigiflazzWebhookStatus("Sukses") !== "SUCCESS" ||
      normalizeDigiflazzWebhookStatus("Gagal") !== "FAILED" ||
      normalizeDigiflazzWebhookStatus("Processing") !== "PENDING" ||
      normalizeDigiflazzWebhookStatus("unexpected") !== "UNKNOWN") {
    throw new Error("provider status mapping failed");
  }
});
