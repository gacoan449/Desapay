import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
type Json = Record<string, unknown>;

const ALLOWED_ORIGINS = new Set(
  (Deno.env.get("ADMIN_ALLOWED_ORIGINS") || "https://desapay-9918f.web.app,https://desapay-9918f.firebaseapp.com")
    .split(",").map((origin) => origin.trim()).filter(Boolean),
);
function corsHeaders(origin?: string | null): Headers {
  const headers = new Headers({
    "content-type": "application/json",
    "cache-control": "no-store",
    "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
    "access-control-allow-methods": "POST, OPTIONS",
    "vary": "Origin",
  });
  if (origin && ALLOWED_ORIGINS.has(origin)) headers.set("access-control-allow-origin", origin);
  return headers;
}
function json(value: unknown, status = 200, origin?: string | null): Response {
  return Response.json(value, { status, headers: corsHeaders(origin) });
}
function text(value: unknown, max = 500): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}
function headers(): Headers {
  return new Headers({ apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}`, "content-type": "application/json" });
}
async function rpc(name: string, args: Json): Promise<any> {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("backend_not_configured");
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST", headers: headers(), body: JSON.stringify(args),
  });
  const result = await response.json().catch(() => null);
  if (!response.ok) throw new Error(text(result?.message || result?.details || result?.hint, 250) || `rpc_${response.status}`);
  return result;
}
async function adminActor(request: Request): Promise<{ uid: string; role: string } | null> {
  const token = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") || "";
  if (!token) return null;
  const claims = await verifyFirebaseIdToken(token, { projectId: PROJECT_ID });
  if (!claims) return null;
  const role = text(claims.adminRole, 40);
  const firebase = claims.firebase && typeof claims.firebase === "object" ? claims.firebase as Json : {};
  if (!["ops", "finance", "super_admin"].includes(role) || firebase.sign_in_second_factor !== "totp") return null;
  const apiKey = Deno.env.get("FIREBASE_WEB_API_KEY") || "";
  if (!apiKey) throw new Error("admin_claim_verification_not_configured");
  const response = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`, {
    method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ idToken: token }),
  });
  if (!response.ok) throw new Error("admin_claim_verification_failed");
  const payload = await response.json() as Json;
  const user = Array.isArray(payload.users) ? payload.users[0] as Json | undefined : undefined;
  if (!user || user.disabled === true || user.localId !== claims.sub) return null;
  let attributes = user.customAttributes;
  if (typeof attributes === "string") { try { attributes = JSON.parse(attributes); } catch { return null; } }
  if (!attributes || typeof attributes !== "object" || (attributes as Json).adminRole !== role) return null;
  return { uid: String(claims.sub), role };
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders(request.headers.get("origin")) });
  const reply = (value: unknown, status = 200) => json(value, status, request.headers.get("origin"));
  if (request.method !== "POST") return reply({ error: "method_not_allowed" }, 405);
  let actor: { uid: string; role: string } | null;
  try { actor = await adminActor(request); } catch { return reply({ error: "admin_verification_unavailable" }, 503); }
  if (!actor) return reply({ error: "forbidden" }, 403);
  let body: Json;
  try { body = await request.json() as Json; } catch { return reply({ error: "invalid_json" }, 400); }
  const data = body.data && typeof body.data === "object" && !Array.isArray(body.data) ? body.data as Json : body;
  const action = text(body.action, 50);
  try {
    await writeAdminAudit({ actorUid: actor.uid, actorRole: actor.role, action, resourceType: "coin_voucher", metadata: data, request });
    if (action === "queue") {
      const url = new URL(`${SUPABASE_URL}/rest/v1/coin_voucher_redemptions`);
      if (text(data.status, 20)) url.searchParams.set("status", `eq.${text(data.status, 20).toUpperCase()}`);
      url.searchParams.set("select", "redemption_id,user_id,voucher_id,voucher_title,coin_cost,status,request_id,voucher_code,created_at,admin_reason");
      url.searchParams.set("order", "created_at.asc");
      url.searchParams.set("limit", "100");
      const response = await fetch(url, { headers: headers() });
      const rows = await response.json().catch(() => null);
      if (!response.ok || !Array.isArray(rows)) throw new Error("voucher_queue_unavailable");
      return reply({ success: true, rows });
    }
    if (action === "upsert_voucher") {
      if (!["ops", "super_admin"].includes(actor.role)) return reply({ error: "forbidden" }, 403);
      const voucherId = text(data.voucherId, 80);
      const title = text(data.title, 160);
      const description = text(data.description, 500);
      const coinCost = Number(data.coinCost);
      if (!voucherId || !title || !Number.isSafeInteger(coinCost) || coinCost <= 0) return reply({ error: "invalid_voucher_catalog_item" }, 400);
      const result = await rpc("coin_upsert_voucher_catalog", {
        p_voucher_id: voucherId, p_title: title, p_description: description,
        p_coin_cost: coinCost, p_is_active: data.isActive !== false,
      });
      return reply(result);
    }
    if (action === "process_redemption") {
      const redemptionId = text(data.redemptionId, 36);
      const decision = text(data.decision, 20).toUpperCase();
      const key = text(data.requestId, 160);
      const voucherCode = text(data.voucherCode, 160);
      const reason = text(data.reason, 500);
      if (!/^[0-9a-f-]{36}$/i.test(redemptionId) || !["FULFILL", "REJECT"].includes(decision)
        || !/^[A-Za-z0-9_-]{16,160}$/.test(key)) return reply({ error: "invalid_voucher_admin_action" }, 400);
      const result = await rpc("coin_process_voucher_redemption", {
        p_redemption_id: redemptionId, p_action: decision, p_actor_uid: actor.uid,
        p_idempotency_key: key, p_voucher_code: voucherCode || null, p_reason: reason,
      });
      return reply(result);
    }
    return reply({ error: "invalid_action" }, 400);
  } catch (error) {
    const message = error instanceof Error ? error.message : "coin_voucher_admin_failed";
    const status = message.includes("not_found") ? 404
      : message.includes("not_pending") || message.includes("not_refundable") || message.includes("idempotency_conflict") ? 409
      : message.includes("backend_not_configured") ? 503 : 400;
    return reply({ error: message }, status);
  }
});
