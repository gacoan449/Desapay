import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { bootstrapLegacyWalletAccount } from "../_shared/legacy_wallet_bootstrap.ts";

import { attachCors, corsPreflightResponse, withCorsJson } from "../_shared/cors.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const encoder = new TextEncoder();
function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}
async function sha256(value: string): Promise<string> {
  return hex(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value))));
}
async function rpc(name: string, body: Record<string, unknown>) {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("wallet_backend_not_configured");
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}`,
      "content-type": "application/json",
    },
    body: JSON.stringify(body),
  });
  const result = await response.json().catch(() => null);
  if (!response.ok) {
    const message = typeof result?.message === "string" ? result.message : "";
    if (message.includes("insufficient_available_balance")) throw new Error("insufficient_balance");
    if (message.includes("wallet_account_not_active")) throw new Error("account_not_active");
    if (message.includes("pin_authorization_invalid_or_consumed")) throw new Error("pin_authorization_invalid");
    if (message.includes("idempotency_conflict")) throw new Error("idempotency_conflict");
    if (message.includes("wallet_account_not_found")) throw new Error("wallet_account_not_found");
    throw new Error("withdrawal_request_failed");
  }
  return result;
}
function destination(input: Record<string, unknown>) {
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

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return corsPreflightResponse(request);
  const json = (data: unknown, status = 200) => withCorsJson(request, data, status);
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ? attachCors(request, auth.response) : json({ error: "unauthorized" }, 401);
  const claims = auth.claims as { sub: string };
  let input: Record<string, unknown>;
  try { input = await request.json(); } catch { return json({ error: "invalid_json" }, 400); }
  const amount = input.amount;
  const key = typeof input.idempotencyKey === "string" ? input.idempotencyKey : "";
  const token = typeof input.authorizationToken === "string" ? input.authorizationToken : "";
  if (!Number.isSafeInteger(amount) || Number(amount) <= 0 || Number(amount) > 100_000_000 ||
      !/^[A-Za-z0-9_-]{16,128}$/.test(key) || !/^[a-f0-9]{64}$/.test(token)) {
    return json({ error: "invalid_request" }, 400);
  }
  try {
    // Ensure a zero-balance account exists for new users; legacy funds are imported
    // only once when no PostgreSQL account exists yet.
    await bootstrapLegacyWalletAccount(claims.sub);
    const dest = destination(input);
    const destinationFingerprint = await sha256(JSON.stringify(dest));
    const requestFingerprint = await sha256(JSON.stringify({ uid: claims.sub, amount: Number(amount), destinationFingerprint }));
    const authorizationHash = await sha256(token);
    const result = await rpc("reserve_withdrawal", {
      p_user_id: claims.sub,
      p_amount: Number(amount),
      p_destination_type: dest.type,
      p_destination_name: dest.name,
      p_destination_account: dest.account,
      p_destination_account_name: dest.accountName,
      p_destination_fingerprint: destinationFingerprint,
      p_request_fingerprint: requestFingerprint,
      p_idempotency_key: key,
      p_authorization_hash: authorizationHash,
    });
    return json(result ?? { success: true });
  } catch (error) {
    const message = error instanceof Error ? error.message : "withdrawal_request_failed";
    const statuses: Record<string, number> = {
      invalid_destination: 400, insufficient_balance: 409, account_not_active: 403,
      pin_authorization_invalid: 401, idempotency_conflict: 409, wallet_account_not_found: 404,
    };
    return json({ error: message }, statuses[message] ?? 503);
  }
});
