import { createHmac, createHash } from "node:crypto";

export function verifyDigiflazzWebhookSignature(rawBody: string, supplied: string, secret: string): boolean {
  if (!rawBody || !secret) return false;
  const expected = createHmac("sha1", secret).update(rawBody, "utf8").digest("hex");
  const received = supplied.replace(/^sha1=/i, "").trim().toLowerCase();
  if (!received || received.length !== expected.length) return false;
  let mismatch = 0;
  for (let i = 0; i < expected.length; i++) mismatch |= expected.charCodeAt(i) ^ received.charCodeAt(i);
  return mismatch === 0;
}
export function digiflazzWebhookEventId(refId: string, rawBody: string): string {
  return `digiflazz:${refId}:${createHash("sha256").update(rawBody, "utf8").digest("hex")}`;
}
export function normalizeDigiflazzWebhookStatus(value: unknown): "SUCCESS" | "FAILED" | "PENDING" | "UNKNOWN" {
  const status = String(value || "").trim().toUpperCase();
  if (["SUKSES", "SUCCESS"].includes(status)) return "SUCCESS";
  if (["GAGAL", "FAILED", "FAIL"].includes(status)) return "FAILED";
  if (["PENDING", "PROCESSING", "IN_PROGRESS"].includes(status)) return "PENDING";
  return "UNKNOWN";
}
