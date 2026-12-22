import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { isAllowedAdminCsClaims } from "../_shared/firebase_jwt.ts";
import { createAdminClient } from "../_shared/admin_client.ts";
import { sendFcm } from "../_shared/fcm.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(data: unknown, init: ResponseInit = {}): Response {
  return Response.json(data, {
    ...init,
    headers: { ...corsHeaders, ...(init.headers || {}) },
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, { status: 405 });

  // Gateway JWT verification is disabled for Firebase RS256 tokens. Verify the
  // Firebase signature, issuer, audience, expiry, and auth_time in this handler.
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ?? json({ error: "unauthorized" }, { status: 401 });
  if (!isAllowedAdminCsClaims(auth.claims)) return json({ error: "forbidden" }, { status: 403 });
  await writeAdminAudit({ actorUid: String(auth.claims.sub), actorRole: String(auth.claims.adminRole || "cs"), action: "send_announcement", resourceType: "announcements", request });

  let input: Record<string, unknown>;
  try {
    input = await request.json();
  } catch {
    return json({ error: "invalid_json" }, { status: 400 });
  }

  const announcementId = typeof input.announcementId === "string" ? input.announcementId.trim() : "";
  const title = typeof input.title === "string" ? input.title.trim() : "";
  const body = typeof input.message === "string" ? input.message.trim() : "";
  if (!/^[A-Za-z0-9_-]{1,150}$/.test(announcementId) ||
      title.length < 1 || title.length > 120 ||
      body.length < 1 || body.length > 1000) {
    return json({ error: "invalid_arguments" }, { status: 400 });
  }

  const serviceAccount = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "";
  if (!serviceAccount) return json({ error: "push_not_configured" }, { status: 503 });

  try {
    const supabase = createAdminClient();
    let sent = 0;
    let failed = 0;
    let removed = 0;
    const pageSize = 500;

    for (let offset = 0; ; offset += pageSize) {
      const { data: rows, error } = await supabase
        .from("push_tokens")
        .select("token")
        .order("updated_at", { ascending: true })
        .range(offset, offset + pageSize - 1);
      if (error) throw error;
      if (!rows?.length) break;

      for (let index = 0; index < rows.length; index += 20) {
        const batch = rows.slice(index, index + 20);
        const results = await Promise.all(batch.map(async (row) => {
          const token = typeof row.token === "string" ? row.token : "";
          if (!token) return { ok: false, unregistered: false, token: "" };
          try {
            const result = await sendFcm(
              serviceAccount,
              token,
              title,
              body,
              announcementId,
              { type: "announcement", announcementId, route: "notifications" },
            );
            return { ...result, token };
          } catch {
            return { ok: false, unregistered: false, token };
          }
        }));

        for (const result of results) {
          if (result.ok) sent++;
          else failed++;
          if (result.unregistered && result.token) {
            const { error: deleteError } = await supabase
              .from("push_tokens")
              .delete()
              .eq("token", result.token);
            if (!deleteError) removed++;
          }
        }
      }
      if (rows.length < pageSize) break;
    }

    return json({ sent, failed, removed, announcementId });
  } catch (error) {
    console.error("Announcement push failed", error instanceof Error ? error.message : "unknown");
    return json({ error: "push_delivery_failed" }, { status: 503 });
  }
});
