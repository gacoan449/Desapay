import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { requestDigiflazzReadOnly } from "../ppob/providers/digiflazz_readonly.ts";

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

async function financeActor(request: Request): Promise<boolean> {
  const authorization = request.headers.get("authorization") || "";
  const token = authorization.toLowerCase().startsWith("bearer ") ? authorization.slice(7).trim() : "";
  if (!token) return false;
  const claims = await verifyFirebaseIdToken(token, { projectId: PROJECT_ID });
  if (!claims || !["finance", "super_admin"].includes(String(claims.adminRole))) return false;
  const firebase = claims.firebase && typeof claims.firebase === "object"
    ? claims.firebase as Json : {};
  if (firebase.sign_in_second_factor !== "totp") return false;

  // Recheck current custom claims to reject revoked/stale admin ID tokens.
  const apiKey = Deno.env.get("FIREBASE_WEB_API_KEY") || "";
  if (!apiKey) throw new Error("firebase_current_claim_verification_not_configured");
  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`,
    { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ idToken: token }) },
  );
  if (!response.ok) throw new Error("firebase_current_claim_lookup_failed");
  const payload = await response.json() as Json;
  const user = Array.isArray(payload.users) ? payload.users[0] as Json | undefined : undefined;
  if (!user || user.localId !== claims.sub || user.disabled === true) return false;
  let customAttributes = user.customAttributes;
  if (typeof customAttributes === "string") {
    try { customAttributes = JSON.parse(customAttributes); } catch { return false; }
  }
  return !!customAttributes && typeof customAttributes === "object" &&
    (customAttributes as Json).adminRole === claims.adminRole;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  try {
    if (!await financeActor(request)) return json({ error: "forbidden" }, 403);
    let input: Json;
    try { input = await request.json() as Json; } catch { return json({ error: "invalid_json" }, 400); }
    const action = input.action;
    const authorization = request.headers.get("authorization") || "";
    const auditToken = authorization.toLowerCase().startsWith("bearer ") ? authorization.slice(7).trim() : "";
    const auditClaims = await verifyFirebaseIdToken(auditToken, { projectId: PROJECT_ID });
    if (!auditClaims?.sub) throw new Error("admin_audit_actor_unavailable");
    await writeAdminAudit({ actorUid: String(auditClaims.sub), actorRole: String(auditClaims.adminRole || "finance"), action: String(action || ""), resourceType: "digiflazz_admin", request });
    if (action !== "price_list" && action !== "balance") return json({ error: "invalid_action" }, 400);
    const username = Deno.env.get("DIGIFLAZZ_USERNAME") || "";
    const apiKey = Deno.env.get("DIGIFLAZZ_API_KEY") || "";
    if (!username || !apiKey) return json({ error: "digiflazz_credentials_missing" }, 503);
    const baseUrl = (Deno.env.get("DIGIFLAZZ_PROXY_URL") || "https://api.digiflazz.com/v1").replace(/\/$/, "");
    const payload = await requestDigiflazzReadOnly(action, { username, apiKey, baseUrl });
    return json(payload);
  } catch (error) {
    const message = error instanceof Error ? error.message : "digiflazz_read_only_failed";
    if (message.includes("credentials_missing")) return json({ error: message }, 503);
    if (message.includes("firebase_current_claim")) return json({ error: "admin_verification_unavailable" }, 503);
    return json({ error: "digiflazz_read_only_failed" }, 502);
  }
});
