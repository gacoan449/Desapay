import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { isAllowedNotificationPublisher, isIdempotencyConflict } from "../_shared/notification_publish_auth.ts";
import { isAllowedNotificationCategory } from "./index.ts";

Deno.test("publish auth rejects missing bearer token", async () => {
  const result = await firebaseAuthGate(new Request("https://local.test", { method: "POST" }), "desapay-9918f");
  assertEquals(result.response?.status, 401);
});

Deno.test("publish auth rejects forged Firebase JWT signature", async () => {
  const enc = (value: unknown) => btoa(JSON.stringify(value)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
  const now = Math.floor(Date.now() / 1000);
  const token = [enc({ alg: "RS256", typ: "JWT", kid: "forged" }), enc({
    iss: "https://securetoken.google.com/desapay-9918f", aud: "desapay-9918f", sub: "attacker",
    exp: now + 300, iat: now, auth_time: now,
  }), "ZmFrZS1zaWduYXR1cmU"].join(".");
  const result = await firebaseAuthGate(new Request("https://local.test", {
    method: "POST", headers: { authorization: `Bearer ${token}` },
  }), "desapay-9918f", async () => Response.json({
    keys: [{ kty: "RSA", kid: "forged", n: "AQAB", e: "AQAB", alg: "RS256", use: "sig" }],
  }));
  assertEquals(result.response?.status, 401);
});

Deno.test("publisher denies users without marketing, ops, or super_admin role", () => {
  assertEquals(isAllowedNotificationPublisher({ adminRole: "user" }), false);
  assertEquals(isAllowedNotificationPublisher({ adminRole: "cs" }), false);
});

Deno.test("publisher requires TOTP for marketing, ops, and super_admin", () => {
  for (const role of ["marketing", "ops", "super_admin"]) {
    assertEquals(isAllowedNotificationPublisher({ adminRole: role }), false);
    assertEquals(isAllowedNotificationPublisher({ adminRole: role, firebase: { sign_in_second_factor: "sms" } }), false);
    assertEquals(isAllowedNotificationPublisher({ adminRole: role, firebase: { sign_in_second_factor: "totp" } }), true);
  }
});

Deno.test("publisher accepts only the expected idempotency unique violation", () => {
  assertEquals(isIdempotencyConflict("23505"), true);
  assertEquals(isIdempotencyConflict("42501"), false);
});

Deno.test("publisher accepts targeted agent_run category without widening other categories", () => {
  assertEquals(isAllowedNotificationCategory("agent_run"), true);
  assertEquals(isAllowedNotificationCategory("promo"), true);
  assertEquals(isAllowedNotificationCategory("unknown"), false);
});
