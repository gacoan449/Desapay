import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { extractBearerToken, firebaseAuthGate } from "./firebase_request_auth.ts";

function base64url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/g, "");
}

function segment(value: unknown): string {
  return base64url(new TextEncoder().encode(JSON.stringify(value)));
}

Deno.test("Bearer token extraction removes a single-space Bearer prefix", () => {
  assertEquals(extractBearerToken("Bearer eyJhbGciOiJSUzI1NiJ9"), "eyJhbGciOiJSUzI1NiJ9");
  assertEquals(extractBearerToken("bearer eyJhbGciOiJSUzI1NiJ9"), "eyJhbGciOiJSUzI1NiJ9");
});

Deno.test("Firebase auth gate returns HTTP 401 when Authorization is absent", async () => {
  const result = await firebaseAuthGate(new Request("https://unit.test"), "desapay-9918f");
  assertEquals(result.claims, null);
  assertEquals(result.response?.status, 401);
});

Deno.test("Firebase auth gate returns HTTP 401 for malformed bearer token", async () => {
  const request = new Request("https://unit.test", { headers: { authorization: "Bearer not-a-jwt" } });
  const result = await firebaseAuthGate(request, "desapay-9918f", async () =>
    new Response(JSON.stringify({ keys: [] }), { status: 200 }));
  assertEquals(result.claims, null);
  assertEquals(result.response?.status, 401);
});

Deno.test("Firebase auth gate returns HTTP 401 when RS256 signature is forged", async () => {
  const now = Math.floor(Date.now() / 1000);
  const good = await crypto.subtle.generateKey(
    { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
    true,
    ["sign", "verify"],
  );
  const attacker = await crypto.subtle.generateKey(
    { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
    true,
    ["sign", "verify"],
  );
  const jwk = await crypto.subtle.exportKey("jwk", good.publicKey);
  const header = segment({ alg: "RS256", typ: "JWT", kid: "unit-test-key" });
  const payload = segment({
    iss: "https://securetoken.google.com/desapay-9918f",
    aud: "desapay-9918f",
    sub: "unit-test-user",
    exp: now + 3600,
    iat: now - 10,
    auth_time: now - 10,
  });
  const signedInput = new TextEncoder().encode(`${header}.${payload}`);
  const signature = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", attacker.privateKey, signedInput));
  const token = `${header}.${payload}.${base64url(signature)}`;
  const request = new Request("https://unit.test", { headers: { authorization: `Bearer ${token}` } });
  const fetcher: typeof fetch = async () => new Response(JSON.stringify({
    keys: [{ ...jwk, kid: "unit-test-key", alg: "RS256", use: "sig" }],
  }), { status: 200, headers: { "cache-control": "max-age=300" } });
  const result = await firebaseAuthGate(request, "desapay-9918f", fetcher);
  assertEquals(result.claims, null);
  assertEquals(result.response?.status, 401);
});
