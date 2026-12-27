import { createAdminClient } from "./admin_client.ts";

type Json = Record<string, unknown>;
const SENSITIVE_KEY = /(pin|password|token|secret|authorization|api.?key|private.?key|credential|otp|totp|signature|hash|assertion)/i;

export function redactAuditValue(value: unknown, depth = 0): unknown {
  if (depth > 6) return "[TRUNCATED]";
  if (Array.isArray(value)) return value.slice(0, 50).map((item) => redactAuditValue(item, depth + 1));
  if (value && typeof value === "object") {
    const result: Json = {};
    for (const [key, item] of Object.entries(value as Json).slice(0, 80)) {
      result[key] = SENSITIVE_KEY.test(key) ? "[REDACTED]" : redactAuditValue(item, depth + 1);
    }
    return result;
  }
  if (typeof value === "string") return value.slice(0, 1000);
  if (typeof value === "number" || typeof value === "boolean" || value === null) return value;
  return String(value).slice(0, 1000);
}

export async function writeAdminAudit(input: {
  actorUid: string;
  actorRole: string;
  action: string;
  resourceType?: string;
  resourceId?: string | null;
  targetUid?: string | null;
  outcome?: string;
  metadata?: unknown;
  request?: Request;
}): Promise<void> {
  const supabase = createAdminClient();
  const requestId = input.request?.headers.get("x-request-id")?.slice(0, 128) || null;
  const { error } = await supabase.from("admin_audit_logs").insert({
    actor_uid: input.actorUid.slice(0, 128),
    actor_role: input.actorRole.slice(0, 40),
    action: input.action.slice(0, 100),
    resource_type: (input.resourceType || "admin").slice(0, 100),
    resource_id: input.resourceId?.slice(0, 180) || null,
    target_uid: input.targetUid?.slice(0, 128) || null,
    outcome: (input.outcome || "REQUESTED").slice(0, 30),
    request_id: requestId,
    metadata: redactAuditValue(input.metadata ?? {}),
  });
  if (error) {
    console.error("admin audit insert failed", error.code);
    throw new Error("admin_audit_write_failed");
  }
}

export async function listAdminAuditLogs(input: {
  cursorCreatedAtMs?: number | null;
  cursorId?: string | null;
  limit?: number;
} = {}): Promise<Json> {
  const supabase = createAdminClient();
  const limit = Math.min(50, Math.max(1, Math.trunc(input.limit || 25)));
  let query = supabase.from("admin_audit_logs")
    .select("id,actor_uid,actor_role,action,resource_type,resource_id,target_uid,outcome,metadata,created_at")
    .order("created_at", { ascending: false })
    .order("id", { ascending: false })
    .limit(limit + 1);
  if (typeof input.cursorCreatedAtMs === "number" && Number.isFinite(input.cursorCreatedAtMs)) {
    const timestamp = new Date(input.cursorCreatedAtMs).toISOString();
    const cursorId = input.cursorId && /^[0-9a-f-]{36}$/i.test(input.cursorId)
      ? input.cursorId : null;
    query = cursorId
      ? query.or(`created_at.lt.${timestamp},and(created_at.eq.${timestamp},id.lt.${cursorId})`)
      : query.lt("created_at", timestamp);
  }
  const { data, error } = await query;
  if (error) throw new Error("admin_audit_read_failed");
  const rows = (data || []).slice(0, limit);
  const items = rows.map((row) => {
    const metadata = row.metadata && typeof row.metadata === "object" ? row.metadata as Json : {};
    const createdAtMs = Date.parse(String(row.created_at));
    return {
      id: row.id,
      action: row.action,
      actorUid: row.actor_uid,
      actorRole: row.actor_role,
      targetUid: row.target_uid || "",
      resourceId: row.resource_id || "",
      resourcePath: row.resource_type || "",
      status: row.outcome || "",
      amount: typeof metadata.amount === "number" ? metadata.amount : null,
      reason: typeof metadata.reason === "string" ? metadata.reason : "",
      previousRole: typeof metadata.previousRole === "string" ? metadata.previousRole : "",
      nextRole: typeof metadata.nextRole === "string" ? metadata.nextRole : "",
      before: redactAuditValue(metadata.before),
      after: redactAuditValue(metadata.after),
      createdAtMs: Number.isFinite(createdAtMs) ? createdAtMs : null,
    };
  });
  const last = items.length ? items[items.length - 1] : null;
  return {
    items,
    nextCursor: data && data.length > limit && last?.createdAtMs
      ? { createdAtMs: last.createdAtMs, id: last.id } : null,
  };
}
