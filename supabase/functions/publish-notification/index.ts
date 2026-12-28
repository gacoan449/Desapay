import { createAdminClient } from "../_shared/admin_client.ts";
import { recordAdminAudit } from "../_shared/audit.ts";
import { sendFcmPayload } from "../_shared/fcm.ts";

const ALLOWED_ROLES = new Set(["super_admin", "marketing", "ops"]);
const ALLOWED_CATEGORIES = new Set(["promo", "pengumuman", "voucher", "transaksi", "agent_run"]);
export function isAllowedNotificationCategory(category: string): boolean {
  return ALLOWED_CATEGORIES.has(category);
}
const BATCH_SIZE = 20;
const MAX_TOKENS_PER_RUN = 400;

function decodeJwtPayload(request: Request): Record<string, unknown> | null {
  const authHeader = request.headers.get("authorization") || "";
  const token = authHeader.replace(/^Bearer\s+/i, "");
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  try {
    const encoded = parts[1].replaceAll("-", "+").replaceAll("_", "/");
    return JSON.parse(atob(encoded + "=".repeat((4 - encoded.length % 4) % 4))) as Record<string, unknown>;
  } catch {
    return null;
  }
}

function isAuthorizedAdmin(payload: Record<string, unknown>): { uid: string; role: string } | null {
  const projectId = Deno.env.get("FIREBASE_PROJECT_ID") || "";
  const issuer = `https://securetoken.google.com/${projectId}`;
  const uid = typeof payload.sub === "string" ? payload.sub : "";
  if (!uid || !projectId || payload.iss !== issuer || payload.aud !== projectId) return null;
  if (typeof payload.exp !== "number" || payload.exp <= Math.floor(Date.now() / 1000)) return null;

  const role = typeof payload.adminRole === "string"
    ? payload.adminRole
    : typeof payload.role === "string"
      ? payload.role
      : "";
  if (!ALLOWED_ROLES.has(role)) return null;

  // Enforce TOTP second factor for super_admin tokens when Firebase MFA metadata is present.
  if (role === "super_admin") {
    const firebase = payload.firebase as Record<string, unknown> | undefined;
    const secondFactor = typeof firebase?.sign_in_second_factor === "string"
      ? firebase.sign_in_second_factor
      : "";
    if (secondFactor !== "totp") return null;
  }
  return { uid, role };
}

if (import.meta.main) Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return Response.json({ error: "method_not_allowed" }, { status: 405 });
  }

  const payload = decodeJwtPayload(request);
  if (!payload) {
    return Response.json({ error: "unauthorized" }, { status: 401 });
  }
  const admin = isAuthorizedAdmin(payload);
  if (!admin) {
    return Response.json({ error: "forbidden" }, { status: 403 });
  }

  let input: Record<string, unknown>;
  try {
    input = await request.json();
  } catch {
    return Response.json({ error: "invalid_json" }, { status: 400 });
  }

  const category = String(input.category || "").trim().toLowerCase();
  const title = String(input.title || "").trim();
  const body = String(input.body || "").trim();
  const routeTarget = String(input.routeTarget || "").trim().slice(0, 120);
  const idempotencyKey = String(input.idempotencyKey || "").trim().slice(0, 120);
  const sendPush = input.sendPush === true;
  const audience = input.audience === "user" ? "user" : "global";
  const targetUid = audience === "user" ? String(input.targetUid || "").trim() : null;

  if (!isAllowedNotificationCategory(category)) {
    return Response.json({ error: "invalid_category" }, { status: 400 });
  }
  if (!title || title.length > 140 || !body || body.length > 1000) {
    return Response.json({ error: "invalid_message" }, { status: 400 });
  }
  if (!idempotencyKey) {
    return Response.json({ error: "missing_idempotency_key" }, { status: 400 });
  }
  if (audience === "user" && !targetUid) {
    return Response.json({ error: "missing_target_uid" }, { status: 400 });
  }
  if (category === "agent_run" && audience !== "user") {
    return Response.json({ error: "agent_run_requires_user_audience" }, { status: 400 });
  }

  let supabase: ReturnType<typeof createAdminClient>;
  try {
    supabase = createAdminClient();
  } catch {
    return Response.json({ error: "service_unavailable" }, { status: 503 });
  }

  // Idempotent insert: duplicate publish calls return the existing notification without re-broadcasting.
  const { data: existing } = await supabase
    .from("app_notifications")
    .select("id")
    .eq("idempotency_key", idempotencyKey)
    .maybeSingle();

  if (existing?.id) {
    return Response.json({
      success: true,
      duplicate: true,
      notificationId: existing.id,
      sentCount: 0,
      failedCount: 0,
      prunedTokens: 0,
    });
  }

  const { data: inserted, error: insertError } = await supabase
    .from("app_notifications")
    .insert({
      audience,
      target_uid: targetUid,
      category,
      title,
      body,
      status: "info",
      route_target: routeTarget,
      idempotency_key: idempotencyKey,
      created_by: admin.uid,
    })
    .select("id")
    .single();

  if (insertError || !inserted?.id) {
    return Response.json({ error: "notification_persist_failed" }, { status: 500 });
  }

  let sentCount = 0;
  let failedCount = 0;
  let prunedTokens = 0;

  const firebaseServiceAccount = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "";
  if (sendPush && firebaseServiceAccount) {
    const query = supabase
      .from("push_tokens")
      .select("token, user_id")
      .order("updated_at", { ascending: false })
      .limit(MAX_TOKENS_PER_RUN);

    const { data: devices, error: tokenError } = audience === "user" && targetUid
      ? await query.eq("user_id", targetUid)
      : await query;

    if (!tokenError && devices && devices.length > 0) {
      for (let i = 0; i < devices.length; i += BATCH_SIZE) {
        const batch = devices.slice(i, i + BATCH_SIZE);
        const results = await Promise.all(batch.map(async (device) => {
          try {
            const res = await sendFcmPayload(
              firebaseServiceAccount,
              device.token,
              title,
              body,
              {
                type: category,
                notificationId: String(inserted.id),
                route: routeTarget,
              },
            );
            if (res.unregistered) {
              await supabase.from("push_tokens").delete().eq("token", device.token).eq("user_id", device.user_id);
              return { ok: false, pruned: true };
            }
            return { ok: res.ok, pruned: false };
          } catch {
            return { ok: false, pruned: false };
          }
        }));
        for (const r of results) {
          if (r.ok) sentCount++;
          else failedCount++;
          if (r.pruned) prunedTokens++;
        }
      }
    }
  }

  await supabase.from("notification_deliveries").insert({
    notification_id: inserted.id,
    push_requested: sendPush,
    sent_count: sentCount,
    failed_count: failedCount,
    pruned_tokens: prunedTokens,
  });

  await recordAdminAudit(supabase, {
    actorUid: admin.uid,
    actorRole: admin.role,
    action: "PUBLISH_NOTIFICATION",
    resourceType: "app_notifications",
    resourceId: String(inserted.id),
    afterState: { audience, category, title, routeTarget, sendPush },
    metadata: { sentCount, failedCount, prunedTokens },
  });

  return Response.json({
    success: true,
    duplicate: false,
    notificationId: inserted.id,
    pushConfigured: Boolean(firebaseServiceAccount),
    sentCount,
    failedCount,
    prunedTokens,
  });
});
