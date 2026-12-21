import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { createAdminClient } from "../_shared/admin_client.ts";
import { sendFcmPayload } from "../_shared/fcm.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (data: unknown, status = 200) =>
  Response.json(data, { status, headers: { ...corsHeaders, "cache-control": "no-store" } });

function allowedPublisher(claims: Record<string, unknown>): boolean {
  if (claims.adminRole === "marketing" || claims.adminRole === "ops") return true;
  if (claims.adminRole !== "super_admin") return false;
  const firebase = claims.firebase && typeof claims.firebase === "object"
    ? claims.firebase as Record<string, unknown> : {};
  return firebase.sign_in_second_factor === "totp";
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ?? json({ error: "unauthorized" }, 401);
  if (!allowedPublisher(auth.claims)) return json({ error: "forbidden" }, 403);

  let input: Record<string, unknown>;
  try { input = await request.json(); } catch { return json({ error: "invalid_json" }, 400); }
  const audience = input.audience;
  const category = input.category;
  const title = typeof input.title === "string" ? input.title.trim() : "";
  const body = typeof input.body === "string" ? input.body.trim() : "";
  const routeTarget = typeof input.routeTarget === "string" ? input.routeTarget.trim() : "notifications";
  const idempotencyKey = typeof input.idempotencyKey === "string" ? input.idempotencyKey.trim() : "";
  const sendPush = input.sendPush === true;
  const showInInbox = input.showInInbox !== false;
  const targetUid = typeof input.targetUid === "string" ? input.targetUid.trim() : null;
  if (!["global", "user"].includes(String(audience)) ||
      !["transaksi", "promo", "pengumuman", "voucher"].includes(String(category)) ||
      title.length < 1 || title.length > 120 || body.length < 1 || body.length > 2000 ||
      !/^[A-Za-z0-9_:/.-]{1,120}$/.test(routeTarget) ||
      !/^[A-Za-z0-9:_-]{8,160}$/.test(idempotencyKey) ||
      (audience === "global" && targetUid !== null) ||
      (audience === "user" && (!targetUid || targetUid.length > 128))) {
    return json({ error: "invalid_arguments" }, 400);
  }

  try {
    const supabase = createAdminClient();
    const { data: inserted, error: insertError } = await supabase.from("app_notifications").insert({
      audience, target_uid: targetUid, category, title, body, status: "info", visible_in_inbox: showInInbox,
      route_target: routeTarget, idempotency_key: idempotencyKey, created_by: String(auth.claims.sub),
    }).select("id").maybeSingle();

    if (insertError) {
      if (insertError.code !== "23505") throw insertError;
      const { data: existing, error: lookupError } = await supabase.from("app_notifications")
        .select("id").eq("idempotency_key", idempotencyKey).maybeSingle();
      if (lookupError || !existing) throw lookupError || new Error("idempotency_lookup_failed");
      return json({ id: existing.id, duplicate: true, sent: 0, failed: 0, pruned: 0 });
    }
    if (!inserted?.id) throw new Error("notification_insert_failed");

    let sent = 0, failed = 0, pruned = 0;
    if (sendPush) {
      const serviceAccount = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "";
      if (!serviceAccount) failed = 1;
      else {
        const pageSize = 500;
        for (let offset = 0; ; offset += pageSize) {
          let query = supabase.from("push_tokens").select("token,user_id")
            .order("updated_at", { ascending: true }).range(offset, offset + pageSize - 1);
          if (audience === "user") query = query.eq("user_id", targetUid);
          const { data: rows, error } = await query;
          if (error) throw error;
          if (!rows?.length) break;
          for (let start = 0; start < rows.length; start += 20) {
            const batch = rows.slice(start, start + 20);
            const results = await Promise.all(batch.map(async (row) => {
              try {
                return { ...(await sendFcmPayload(serviceAccount, row.token, title, body, {
                  type: category, category, notificationId: inserted.id, route: routeTarget,
                })), token: row.token };
              } catch { return { ok: false, unregistered: false, token: row.token }; }
            }));
            for (const result of results) {
              if (result.ok) sent++; else failed++;
              if (result.unregistered) {
                const { error: deleteError } = await supabase.from("push_tokens").delete().eq("token", result.token);
                if (!deleteError) pruned++;
              }
            }
          }
          if (rows.length < pageSize) break;
        }
      }
    }
    const { error: deliveryError } = await supabase.from("notification_deliveries").insert({
      notification_id: inserted.id, push_requested: sendPush, sent_count: sent,
      failed_count: failed, pruned_tokens: pruned,
    });
    if (deliveryError) throw deliveryError;
    return json({ id: inserted.id, duplicate: false, sent, failed, pruned, warning: sendPush && failed > 0 ? "partial_delivery" : null });
  } catch (error) {
    console.error("publish-notification failed", error instanceof Error ? error.message : "unknown");
    return json({ error: "notification_publish_failed" }, 503);
  }
});
