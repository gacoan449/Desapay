import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { submitDigiflazzTransaction } from "../ppob/providers/digiflazz_transaction.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const corsHeaders = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
};
type Json = Record<string, unknown>;

function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: corsHeaders });
}

async function superAdminActor(request: Request): Promise<{ uid: string } | null> {
  const authorization = request.headers.get("authorization") || "";
  const token = authorization.toLowerCase().startsWith("bearer ") ? authorization.slice(7).trim() : "";
  if (!token) return null;
  const claims = await verifyFirebaseIdToken(token, { projectId: PROJECT_ID });
  if (!claims || claims.adminRole !== "super_admin") return null;
  const firebase = claims.firebase && typeof claims.firebase === "object"
    ? claims.firebase as Json : {};
  if (firebase.sign_in_second_factor !== "totp") return null;

  const apiKey = Deno.env.get("FIREBASE_WEB_API_KEY") || "";
  if (!apiKey) throw new Error("admin_current_claim_verification_not_configured");
  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`,
    { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ idToken: token }) },
  );
  if (!response.ok) throw new Error("admin_current_claim_lookup_failed");
  const payload = await response.json() as Json;
  const user = Array.isArray(payload.users) ? payload.users[0] as Json | undefined : undefined;
  if (!user || user.localId !== claims.sub || user.disabled === true) return null;
  let attributes = user.customAttributes;
  if (typeof attributes === "string") {
    try { attributes = JSON.parse(attributes); } catch { return null; }
  }
  if (!attributes || typeof attributes !== "object" ||
      (attributes as Json).adminRole !== "super_admin") return null;
  return { uid: String(claims.sub) };
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  try {
    const actor = await superAdminActor(request);
    if (!actor) return json({ error: "forbidden_super_admin_only" }, 403);

    let input: Json;
    try { input = await request.json() as Json; } catch { return json({ error: "invalid_json" }, 400); }
    if (input.action !== "test") return json({ error: "invalid_action" }, 400);

    await writeAdminAudit({
      actorUid: actor.uid,
      actorRole: "super_admin",
      action: "digiflazz_development_test",
      resourceType: "digiflazz_dev_test",
      request,
    });

    const username = Deno.env.get("DIGIFLAZZ_DEV_USERNAME") || "";
    const apiKey = Deno.env.get("DIGIFLAZZ_DEV_API_KEY") || "";
    const buyerSkuCode = Deno.env.get("DIGIFLAZZ_DEV_TEST_SKU") || "";
    const customerNo = Deno.env.get("DIGIFLAZZ_DEV_TEST_CUSTOMER_NO") || "";
    if (!username || !apiKey || !buyerSkuCode || !customerNo) {
      return json({
        error: "digiflazz_dev_test_not_configured",
        required_secrets: [
          "DIGIFLAZZ_DEV_USERNAME",
          "DIGIFLAZZ_DEV_API_KEY",
          "DIGIFLAZZ_DEV_TEST_SKU",
          "DIGIFLAZZ_DEV_TEST_CUSTOMER_NO",
        ],
      }, 503);
    }

    const refId = `dp-test-${crypto.randomUUID().replaceAll("-", "").slice(0, 24)}`;
    const result = await submitDigiflazzTransaction(
      {
        username,
        apiKey,
        baseUrl: (Deno.env.get("DIGIFLAZZ_DEV_PROXY_URL") || "https://api.digiflazz.com/v1").replace(/\/$/, ""),
      },
      { buyerSkuCode, customerNo, refId },
      fetch,
      true,
    );

    return json({
      success: result.outcome === "SUCCESS",
      mode: "DEVELOPMENT_TEST",
      outcome: result.outcome,
      provider_status: result.providerStatus,
      message: result.message,
      ref_id: refId,
      buyer_sku_code: buyerSkuCode,
      note: "No customer wallet, PIN, ledger, or production transaction was accessed.",
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "digiflazz_dev_test_failed";
    console.error("[digiflazz-test] failed", {
      error_code: /^[a-z0-9_]{1,80}$/.test(message) ? message : "digiflazz_dev_test_failed",
    });
    if (message.includes("admin_current_claim")) return json({ error: "admin_verification_unavailable" }, 503);
    return json({ error: "digiflazz_dev_test_failed" }, 502);
  }
});
