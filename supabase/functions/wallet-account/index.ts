import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { bootstrapLegacyWalletAccount } from "../_shared/legacy_wallet_bootstrap.ts";
import { attachCors, corsPreflightResponse, withCorsJson } from "../_shared/cors.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return corsPreflightResponse(request);
  const json = (data: unknown, status = 200) => withCorsJson(request, data, status);
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) {
    return auth.response ? attachCors(request, auth.response) : json({ error: "unauthorized" }, 401);
  }

  let body: Record<string, unknown>;
  try {
    const parsed = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return json({ error: "invalid_json" }, 400);
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  if (body.action !== "ensure") return json({ error: "invalid_action" }, 400);

  try {
    const claims = auth.claims as { sub: string };
    const result = await bootstrapLegacyWalletAccount(claims.sub);
    return json({ success: true, outcome: result.outcome ?? "READY" });
  } catch {
    return json({ error: "wallet_account_initialization_failed" }, 503);
  }
});
