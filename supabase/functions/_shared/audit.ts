import type { createAdminClient } from "./admin_client.ts";

const REDACTED_KEYS = new Set([
  "pin",
  "pinhash",
  "password",
  "secret",
  "token",
  "private_key",
  "apikey",
  "api_key",
  "authorization",
]);

function sanitize(value: unknown): unknown {
  if (value === null || value === undefined) return null;
  if (Array.isArray(value)) return value.slice(0, 25).map(sanitize);
  if (typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      if (REDACTED_KEYS.has(k.toLowerCase())) {
        out[k] = "[REDACTED]";
      } else {
        out[k] = sanitize(v);
      }
    }
    return out;
  }
  return value;
}

export async function recordAdminAudit(
  supabase: ReturnType<typeof createAdminClient>,
  entry: {
    actorUid: string;
    actorRole: string;
    action: string;
    resourceType: string;
    resourceId: string;
    beforeState?: unknown;
    afterState?: unknown;
    metadata?: Record<string, unknown>;
  },
): Promise<void> {
  const { error } = await supabase.from("admin_audit_logs").insert({
    actor_uid: entry.actorUid,
    actor_role: entry.actorRole,
    action: entry.action.slice(0, 100),
    resource_type: entry.resourceType.slice(0, 80),
    resource_id: entry.resourceId.slice(0, 180),
    before_state: entry.beforeState === undefined ? null : sanitize(entry.beforeState),
    after_state: entry.afterState === undefined ? null : sanitize(entry.afterState),
    metadata: sanitize(entry.metadata ?? {}) ?? {},
  });
  if (error) {
    console.error("Failed to persist admin audit log", error.code);
  }
}
