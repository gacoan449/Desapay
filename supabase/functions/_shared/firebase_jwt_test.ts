import {
  isAllowedAdminCsClaims,
  verifyFirebaseIdToken,
} from "./firebase_jwt.ts";

const PROJECT_ID = "desapay-9918f";
const KID = "test-firebase-key-1";
const encoder = new TextEncoder();
const keyPairPromise = crypto.subtle.generateKey(
  {
    name: "RSASSA-PKCS1-v1_5",
    modulusLength: 2048,
    publicExponent: Uint8Array.of(1, 0, 1),
    hash: "SHA-256",
  },
  true,
  ["sign", "verify"],
) as Promise<CryptoKeyPair>;
const jwkPromise = keyPairPromise.then(async (pair) => ({
  ...(await crypto.subtle.exportKey("jwk", pair.publicKey)),
  kid: KID,
  alg: "RS256",
  use: "sig",
}));

function base64Url(value: Uint8Array | string): string {
  const bytes = typeof value === "string" ? encoder.encode(value) : value;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

async function signedToken(overrides: Record<string, unknown> = {}, kid = KID): Promise<string> {
  const pair = await keyPairPromise;
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({alg: "RS256", typ: "JWT", kid}));
  const payload = base64Url(JSON.stringify({
    iss: `https://securetoken.google.com/${PROJECT_ID}`,
    aud: PROJECT_ID,
    sub: "firebase-user-123",
    iat: now - 30,
    auth_time: now - 30,
    exp: now + 3600,
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
    ...overrides,
  }));
  const unsigned = `${header}.${payload}`;
  const signature = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    pair.privateKey,
    encoder.encode(unsigned),
  ));
  return `${unsigned}.${base64Url(signature)}`;
}

function mockFetcher() {
  return async (_input: RequestInfo | URL, _init?: RequestInit) =>
    new Response(JSON.stringify({keys: [await jwkPromise]}), {
      status: 200,
      headers: {"content-type": "application/json", "cache-control": "public, max-age=3600"},
    });
}

Deno.test("accepts a correctly signed Firebase ID token for the configured project", async () => {
  const now = Math.floor(Date.now() / 1000);
  const token = await signedToken();
  const claims = await verifyFirebaseIdToken(token, {
    projectId: PROJECT_ID,
    nowSeconds: now,
    fetcher: mockFetcher(),
  });
  if (!claims || claims.sub !== "firebase-user-123") throw new Error("valid token rejected");
});

Deno.test("rejects a tampered signature", async () => {
  const token = await signedToken();
  const parts = token.split(".");
  parts[2] = `${parts[2][0] === "A" ? "B" : "A"}${parts[2].slice(1)}`;
  const claims = await verifyFirebaseIdToken(parts.join("."), {
    projectId: PROJECT_ID,
    fetcher: mockFetcher(),
  });
  if (claims !== null) throw new Error("tampered signature accepted");
});

Deno.test("rejects a wrong issuer, audience, expiry, or signing key id", async () => {
  const cases: Array<{overrides: Record<string, unknown>; kid?: string}> = [
    {overrides: {iss: "https://attacker.example"}},
    {overrides: {aud: "another-project"}},
    {overrides: {exp: Math.floor(Date.now() / 1000) - 1}},
    {overrides: {}, kid: "unknown-key"},
  ];
  for (const item of cases) {
    const token = await signedToken(item.overrides, item.kid || KID);
    const claims = await verifyFirebaseIdToken(token, {
      projectId: PROJECT_ID,
      fetcher: mockFetcher(),
    });
    if (claims !== null) throw new Error("invalid Firebase token accepted");
  }
});

Deno.test("rejects malformed token input", async () => {
  const claims = await verifyFirebaseIdToken("not.a.firebase.token", {
    projectId: PROJECT_ID,
    fetcher: mockFetcher(),
  });
  if (claims !== null) throw new Error("malformed token accepted");
});

Deno.test("requires TOTP for CS and Super Admin authorization", () => {
  if (!isAllowedAdminCsClaims({
    adminRole: "cs",
    firebase: {sign_in_second_factor: "totp"},
  })) throw new Error("TOTP CS role rejected");
  if (!isAllowedAdminCsClaims({
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  })) throw new Error("TOTP Super Admin rejected");
  for (const claims of [
    {adminRole: "cs"},
    {adminRole: "cs", firebase: {sign_in_second_factor: "phone"}},
    {adminRole: "super_admin", firebase: {sign_in_second_factor: "phone"}},
    {adminRole: "super_admin"},
    {adminRole: "finance"},
    {adminRole: "user"},
  ]) {
    if (isAllowedAdminCsClaims(claims)) throw new Error("unauthorized admin role accepted");
  }
});
