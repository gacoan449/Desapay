const FIREBASE_SECURE_TOKEN_JWKS_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";
const CLOCK_SKEW_SECONDS = 60;
const MAX_TOKEN_LENGTH = 16_384;

type FirebaseJwtClaims = Record<string, unknown> & {
  sub: string;
  iss: string;
  aud: string;
  exp: number;
  iat: number;
  auth_time: number;
  adminRole?: string;
  firebase?: Record<string, unknown>;
};

type VerifyOptions = {
  projectId?: string;
  nowSeconds?: number;
  fetcher?: typeof fetch;
};

type JwkSet = { keys?: JsonWebKey[] };
const JWKS_REFRESH_COOLDOWN_MS = 60_000;
let cachedJwks: { keys: JsonWebKey[]; expiresAt: number; fetchedAt: number } | null = null;

function decodeBase64Url(segment: string): Uint8Array | null {
  if (!segment || !/^[A-Za-z0-9_-]+$/.test(segment)) return null;
  try {
    const normalized = segment.replaceAll("-", "+").replaceAll("_", "/");
    const binary = atob(normalized + "=".repeat((4 - normalized.length % 4) % 4));
    return Uint8Array.from(binary, (character) => character.charCodeAt(0));
  } catch {
    return null;
  }
}

function decodeJsonSegment(segment: string): Record<string, unknown> | null {
  const bytes = decodeBase64Url(segment);
  if (!bytes) return null;
  try {
    const value = JSON.parse(new TextDecoder().decode(bytes));
    return value && typeof value === "object" && !Array.isArray(value) ? value : null;
  } catch {
    return null;
  }
}

async function loadJwks(fetcher: typeof fetch, useCache: boolean): Promise<JsonWebKey[]> {
  const now = Date.now();
  if (useCache && cachedJwks && cachedJwks.expiresAt > now) return cachedJwks.keys;

  const response = await fetcher(FIREBASE_SECURE_TOKEN_JWKS_URL, {
    headers: {accept: "application/json"},
  });
  if (!response.ok) throw new Error("firebase_signing_keys_unavailable");
  const data = await response.json() as JwkSet;
  if (!Array.isArray(data.keys) || data.keys.length === 0) {
    throw new Error("firebase_signing_keys_invalid");
  }

  const cacheControl = response.headers.get("cache-control") || "";
  const match = cacheControl.match(/max-age=(\d+)/i);
  const ttlSeconds = match ? Math.min(Math.max(Number(match[1]), 60), 21_600) : 3600;
  if (fetcher === fetch) {
    cachedJwks = { keys: data.keys, expiresAt: now + ttlSeconds * 1000, fetchedAt: now };
  }
  return data.keys;
}

export async function verifyFirebaseIdToken(
  token: string,
  options: VerifyOptions = {},
): Promise<FirebaseJwtClaims | null> {
  const projectId = options.projectId || Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
  const fetcher = options.fetcher || fetch;
  const now = options.nowSeconds ?? Math.floor(Date.now() / 1000);
  if (!projectId || typeof token !== "string" || token.length > MAX_TOKEN_LENGTH) return null;

  const parts = token.split(".");
  if (parts.length !== 3) return null;
  const header = decodeJsonSegment(parts[0]);
  const claims = decodeJsonSegment(parts[1]) as FirebaseJwtClaims | null;
  const signature = decodeBase64Url(parts[2]);
  if (!header || !claims || !signature || header.alg !== "RS256" ||
      typeof header.kid !== "string" || !header.kid ||
      (Array.isArray(header.crit) && header.crit.length > 0)) return null;
  const keyId = header.kid as string;

  if (claims.iss !== `https://securetoken.google.com/${projectId}` ||
      claims.aud !== projectId ||
      typeof claims.sub !== "string" || claims.sub.length < 1 || claims.sub.length > 128 ||
      typeof claims.exp !== "number" || !Number.isFinite(claims.exp) || claims.exp <= now ||
      typeof claims.iat !== "number" || !Number.isFinite(claims.iat) ||
      claims.iat > now + CLOCK_SKEW_SECONDS ||
      typeof claims.auth_time !== "number" || !Number.isFinite(claims.auth_time) ||
      claims.auth_time > now + CLOCK_SKEW_SECONDS ||
      claims.auth_time > claims.iat + CLOCK_SKEW_SECONDS ||
      claims.exp <= claims.iat ||
      ("nbf" in claims && (typeof claims.nbf !== "number" ||
        !Number.isFinite(claims.nbf) || claims.nbf > now + CLOCK_SKEW_SECONDS))) {
    return null;
  }

  try {
    const findKey = (available: JsonWebKey[]) => available.find((key) =>
      (key as JsonWebKey & {kid?: string; alg?: string; use?: string}).kid === keyId &&
      key.kty === "RSA" &&
      ((key as JsonWebKey & {alg?: string}).alg === undefined ||
        (key as JsonWebKey & {alg?: string}).alg === "RS256") &&
      ((key as JsonWebKey & {use?: string}).use === undefined ||
        (key as JsonWebKey & {use?: string}).use === "sig")
    );
    let keys = await loadJwks(fetcher, fetcher === fetch);
    let jwk = findKey(keys);
    // Refresh once when a token references a key not present in the cached set, respecting cooldown.
    if (!jwk) {
      const canRefresh = fetcher !== fetch || !cachedJwks || (Date.now() - cachedJwks.fetchedAt) >= JWKS_REFRESH_COOLDOWN_MS;
      if (canRefresh) {
        keys = await loadJwks(fetcher, false);
        jwk = findKey(keys);
      }
    }
    if (!jwk) return null;

    const publicKey = await crypto.subtle.importKey(
      "jwk",
      jwk,
      {name: "RSASSA-PKCS1-v1_5", hash: "SHA-256"},
      false,
      ["verify"],
    );
    const signatureBuffer = new Uint8Array(signature).buffer as ArrayBuffer;
    const valid = await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      publicKey,
      signatureBuffer,
      new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
    );
    return valid ? claims : null;
  } catch {
    return null;
  }
}

export function isAllowedAdminCsClaims(claims: Record<string, unknown>): boolean {
  if (claims.adminRole !== "cs" && claims.adminRole !== "super_admin") return false;
  const firebase = claims.firebase && typeof claims.firebase === "object"
    ? claims.firebase as Record<string, unknown>
    : {};
  return firebase.sign_in_second_factor === "totp";
}
