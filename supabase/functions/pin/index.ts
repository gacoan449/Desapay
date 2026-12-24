import scryptJs from "npm:scrypt-js@3.0.1";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";

const { scrypt } = scryptJs;

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const N = 16_384, R = 8, P = 1, KEY_BYTES = 64;
const encoder = new TextEncoder();

function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
}
function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}
function randomHex(size: number): string {
  const bytes = new Uint8Array(size); crypto.getRandomValues(bytes); return hex(bytes);
}
async function sha256(value: string): Promise<string> {
  return hex(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value))));
}
async function derive(pin: string, salt: string): Promise<string> {
  const key = await scrypt(encoder.encode(pin), encoder.encode(salt), N, R, P, KEY_BYTES);
  return hex(key);
}
function validPin(value: unknown): value is string { return typeof value === "string" && /^\d{6}$/.test(value); }
function weakPin(pin: string): boolean {
  return /^(\d)\1{5}$/.test(pin) || pin === "123456" || pin === "654321";
}
function normalizeDestination(input: Record<string, unknown>) {
  const value = {
    type: typeof input.destinationType === "string" ? input.destinationType.trim().toLowerCase() : "",
    name: typeof input.destinationName === "string" ? input.destinationName.trim() : "",
    account: typeof input.destinationAccount === "string" ? input.destinationAccount.trim().replace(/\s+/g, "") : "",
    accountName: typeof input.destinationAccountName === "string" ? input.destinationAccountName.trim() : "",
  };
  if (!/^[a-z0-9_-]{2,32}$/.test(value.type) || value.name.length < 1 || value.name.length > 80 ||
      value.account.length < 3 || value.account.length > 120 || value.accountName.length < 1 || value.accountName.length > 100) {
    throw new Error("invalid_destination");
  }
  return value;
}
async function rest(path: string, init: RequestInit = {}) {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("wallet_backend_not_configured");
  const response = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}`,
      "content-type": "application/json", ...(init.headers || {}),
    },
  });
  const body = await response.text();
  if (!response.ok) throw new Error(`wallet_backend_http_${response.status}`);
  return body ? JSON.parse(body) : null;
}
async function getSecurity(uid: string) {
  const rows = await rest(`user_security?user_id=eq.${encodeURIComponent(uid)}&select=user_id,pin_salt,pin_hash,failed_attempts,locked_until,pin_version`);
  return Array.isArray(rows) ? rows[0] ?? null : null;
}
async function verifyPin(uid: string, pin: string, security: Record<string, unknown>) {
  const lockedUntil = security.locked_until ? Date.parse(String(security.locked_until)) : 0;
  if (Number.isFinite(lockedUntil) && lockedUntil > Date.now()) throw new Error("pin_locked");
  const salt = String(security.pin_salt || "");
  const expected = String(security.pin_hash || "");
  if (!salt || !/^[a-f0-9]{128}$/i.test(expected)) throw new Error("pin_not_set");
  const actual = await derive(pin, salt);
  const ok = actual.length === expected.length && actual === expected;
  const result = await rest("rpc/record_pin_attempt", {
    method: "POST", body: JSON.stringify({ p_user_id: uid, p_valid: ok }),
  });
  if (!ok || !result?.ok) throw new Error(result?.reason === "locked" ? "pin_locked" : "invalid_pin");
  return Number(security.pin_version || 0);
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok");
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ?? json({ error: "unauthorized" }, 401);
  const claims = auth.claims as { sub: string };
  let rawInput: Record<string, unknown>;
  try {
    const parsed = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return json({ error: "invalid_json" }, 400);
    }
    rawInput = parsed as Record<string, unknown>;
  } catch {
    return json({ error: "invalid_json" }, 400);
  }
  // SupabaseBusinessFunctions.invoke wraps arguments as { action, data }.
  // Accept that canonical envelope while retaining compatibility with direct callers.
  const nested = rawInput.data && typeof rawInput.data === "object" && !Array.isArray(rawInput.data)
    ? rawInput.data as Record<string, unknown>
    : null;
  const input: Record<string, unknown> = nested
    ? { ...nested, action: rawInput.action }
    : rawInput;
  const action = input.action;
  if (!["status", "create", "change", "verify", "authorize_withdrawal", "authorize_purchase", "authorize_belanjaku"].includes(String(action))) return json({ error: "invalid_action" }, 400);
  const uid = claims.sub;
  try {
    const security = await getSecurity(uid);
    if (action === "status") {
      return json({ hasPin: Boolean(security?.pin_hash), lockedUntil: security?.locked_until ?? null });
    }
    if (action === "create") {
      if (!validPin(input.pin) || weakPin(input.pin)) return json({ error: "pin_must_be_six_digits_and_not_weak" }, 400);
      if (security?.pin_hash) return json({ error: "pin_already_set" }, 409);
      const salt = randomHex(16);
      const hash = await derive(input.pin, salt);
      const saved = await rest("rpc/save_user_pin", {
        method: "POST",
        body: JSON.stringify({ p_user_id: uid, p_salt: salt, p_hash: hash, p_expected_version: 0, p_create: true }),
      });
      if (!saved?.ok) return json({ error: "pin_already_set_or_conflict" }, 409);
      return json({ success: true });
    }
    if (!validPin(input.pin)) return json({ error: "invalid_pin_format" }, 400);
    if (!security?.pin_hash) return json({ error: "pin_not_set" }, 409);
    const version = await verifyPin(uid, input.pin, security);
    if (action === "verify") return json({ success: true });
    if (action === "change") {
      if (!validPin(input.newPin) || weakPin(input.newPin) || input.newPin === input.pin) {
        return json({ error: "new_pin_invalid_or_weak" }, 400);
      }
      const salt = randomHex(16), hash = await derive(input.newPin, salt);
      const saved = await rest("rpc/save_user_pin", {
        method: "POST",
        body: JSON.stringify({ p_user_id: uid, p_salt: salt, p_hash: hash, p_expected_version: version, p_create: false }),
      });
      if (!saved?.ok) return json({ error: "pin_update_conflict" }, 409);
      return json({ success: true });
    }
    if (action === "authorize_purchase" || action === "authorize_belanjaku") {
      const requestId = typeof input.requestId === "string" ? input.requestId.trim() : "";
      const sku = action === "authorize_belanjaku" ? "BELANJAKU_BALANCE" :
        (typeof input.sku === "string" ? input.sku.trim() : "");
      const customerNo = action === "authorize_belanjaku"
        ? (typeof input.fingerprint === "string" ? input.fingerprint.trim() : "")
        : (typeof input.customerNo === "string" ? input.customerNo.trim() : "");
      if (action === "authorize_belanjaku") {
        if (!/^[A-Fa-f0-9]{32}$/.test(requestId) || !/^[a-f0-9]{64}$/.test(customerNo)) {
          return json({ error: "invalid_checkout_authorization" }, 400);
        }
      } else if (!/^[A-Za-z0-9_-]{1,128}$/.test(requestId) || !sku || sku.length > 100 ||
        !customerNo || customerNo.length > 100) {
        return json({ error: "invalid_purchase_authorization" }, 400);
      }
      const token = randomHex(32);
      const tokenHash = await sha256(token);
      await rest("purchase_pin_authorizations", {
        method: "POST", headers: { Prefer: "return=minimal" },
        body: JSON.stringify({
          token_hash: tokenHash, user_id: uid,
          purpose: action === "authorize_belanjaku" ? "belanjaku" : "ppob",
          request_id: requestId, sku, customer_no: customerNo,
          expires_at: new Date(Date.now() + 120_000).toISOString(),
        }),
      });
      return json(action === "authorize_belanjaku"
        ? { authorizationId: token }
        : { authorizationId: token });
    }
    const amount = input.amount;
    if (!Number.isSafeInteger(amount) || Number(amount) <= 0 || Number(amount) > 100_000_000) {
      return json({ error: "invalid_amount" }, 400);
    }
    const destination = normalizeDestination(input);
    const destinationFingerprint = await sha256(JSON.stringify(destination));
    const token = randomHex(32);
    const tokenHash = await sha256(token);
    const expiresAt = new Date(Date.now() + 120_000).toISOString();
    await rest("pin_authorizations", {
      method: "POST", headers: { Prefer: "return=minimal" },
      body: JSON.stringify({
        token_hash: tokenHash, user_id: uid, purpose: "withdrawal",
        amount: Number(amount), destination_fingerprint: destinationFingerprint,
        expires_at: expiresAt,
      }),
    });
    return json({ success: true, authorizationToken: token, expiresAt });
  } catch (error) {
    const message = error instanceof Error ? error.message : "pin_operation_failed";
    if (message === "pin_locked") return json({ error: message }, 423);
    if (message === "pin_not_set") return json({ error: message }, 409);
    if (message === "invalid_pin") return json({ error: message }, 401);
    if (message === "invalid_destination") return json({ error: message }, 400);
    return json({ error: "pin_operation_failed" }, 503);
  }
});
