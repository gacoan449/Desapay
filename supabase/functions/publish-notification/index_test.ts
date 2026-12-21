import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";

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
