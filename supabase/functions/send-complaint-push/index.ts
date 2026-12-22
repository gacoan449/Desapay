import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { firebaseUidFromVerifiedRequest } from "../_shared/firebase_uid.ts";
import { createAdminClient } from "../_shared/admin_client.ts";
import { sendFcm } from "../_shared/fcm.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
function json(data: unknown, init: ResponseInit = {}): Response {
  return Response.json(data, { ...init, headers: { ...corsHeaders, ...(init.headers || {}) } });
}

function claimsFromRequest(request: Request): Record<string, unknown> | null {
  const token = (request.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  try {
    const encoded = parts[1].replaceAll("-", "+").replaceAll("_", "/");
    return JSON.parse(atob(encoded + "=".repeat((4 - encoded.length % 4) % 4)));
  } catch { return null; }
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", {
    headers: corsHeaders,
  });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, { status: 405 });
  const actorUid = firebaseUidFromVerifiedRequest(request);
  const claims = claimsFromRequest(request);
  if (!actorUid || !claims) return json({ error: "unauthorized" }, { status: 401 });
  const role = claims.adminRole;
  const firebase = claims.firebase && typeof claims.firebase === "object"
    ? claims.firebase as Record<string, unknown> : {};
  if (!["cs", "super_admin"].includes(String(role)) ||
      (role === "super_admin" && firebase.sign_in_second_factor !== "totp")) {
    return json({ error: "forbidden" }, { status: 403 });
  }
  await writeAdminAudit({ actorUid: actorUid, actorRole: String(role), action: "send_complaint_push", resourceType: "customer_support", request });
  let input: Record<string, unknown>;
  try { input = await request.json(); } catch { return json({ error: "invalid_json" }, { status: 400 }); }
  const uid = typeof input.uid === "string" ? input.uid.trim() : "";
  const ticketId = typeof input.ticketId === "string" ? input.ticketId.trim() : "";
  if (!uid || uid.length > 128 || !ticketId || ticketId.length > 150) {
    return json({ error: "invalid_arguments" }, { status: 400 });
  }
  try {
    const supabase = createAdminClient();
    const { data, error } = await supabase.from("push_tokens")
      .select("token").eq("user_id", uid).limit(20);
    if (error) throw error;
    const serviceAccount = Deno.env.get("FIREBASE_CS_SERVICE_ACCOUNT_JSON") || Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "";
    if (!serviceAccount) return json({ error: "push_not_configured" }, { status: 503 });
    let sent = 0;
    let removed = 0;
    for (const row of data || []) {
      const token = typeof row.token === "string" ? row.token : "";
      if (!token) continue;
      const result = await sendFcm(serviceAccount, token,
        "Balasan Customer Service", "Ada balasan baru untuk keluhan Anda di DesaPay.", ticketId);
      if (result.ok) sent++;
      if (result.unregistered) {
        await supabase.from("push_tokens").delete().eq("token", token).eq("user_id", uid);
        removed++;
      }
    }
    return json({ sent, removed });
  } catch {
    return json({ error: "push_delivery_failed" }, { status: 503 });
  }
});
