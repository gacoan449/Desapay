/** Server-side cache for the authoritative Sahabat runtime snapshot. */
export interface SahabatRuntimeSnapshot {
  control_plane: Record<string, unknown>;
  chat_config: Record<string, unknown>;
  models: Record<string, unknown>[];
  health: Record<string, unknown>[];
  plugins: Record<string, unknown>[];
  loadedAt: number;
  degraded: boolean;
}
interface RpcClient {
  rpc: (fn: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { code?: string; message?: string } | null }>;
}
interface CacheEntry { snapshot: SahabatRuntimeSnapshot; expiresAt: number; }
const DEFAULT_TTL_MS = 30_000;
const cacheByClient = new WeakMap<object, CacheEntry>();

export function defaultSahabatRuntimeSnapshot(now = Date.now()): SahabatRuntimeSnapshot {
  return {
    control_plane: {
      context_strategy: "sliding_token_budget", context_max_messages: 6, context_max_tokens: 8192,
      agent_max_steps: 8, loop_repeat_threshold: 3, allow_client_auto_approve: false,
      sse_heartbeat_ms: 15_000, allow_mutations: false,
      timeout_budgets: { config_ms: 5000, ttft_ms: 25000, model_total_ms: 45000, tool_call_ms: 25000, loop_total_ms: 90000, image_ms: 45000 },
      retry_policy: { max_retries: 2, base_delay_ms: 400, max_delay_ms: 4000, jitter_ratio: 0.25 },
    },
    chat_config: {}, models: [], health: [], plugins: [], loadedAt: now, degraded: true,
  };
}
function cloneSnapshot(snapshot: SahabatRuntimeSnapshot): SahabatRuntimeSnapshot {\n  return structuredClone(snapshot);\n}\nfunction asRecord(value: unknown): Record<string, unknown> {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : {};
}
function asRows(value: unknown): Record<string, unknown>[] {
  return Array.isArray(value) ? value.filter((item): item is Record<string, unknown> => !!item && typeof item === "object" && !Array.isArray(item)) : [];
}
export function clearSahabatRuntimeCache(client?: RpcClient): void {
  if (client) cacheByClient.delete(client as object);
}
export async function getSahabatRuntimeSnapshot(adminClient: RpcClient, ttlMs = DEFAULT_TTL_MS, timeoutMs = 5_000): Promise<SahabatRuntimeSnapshot> {
  const now = Date.now();
  const cached = cacheByClient.get(adminClient as object);
  if (cached && cached.expiresAt > now) return cloneSnapshot(cached.snapshot);
  try {
    let timeoutId: ReturnType<typeof setTimeout> | undefined;
    const timeout = new Promise<never>((_resolve, reject) => {
      timeoutId = setTimeout(() => reject(new DOMException("runtime snapshot timeout", "TimeoutError")), Math.max(250, Math.min(timeoutMs, 30_000)));
    });
    let result: { data: unknown; error: { code?: string; message?: string } | null };
    try {
      result = await Promise.race([Promise.resolve(adminClient.rpc("get_ai_runtime_snapshot")), timeout]);
    } finally {
      if (timeoutId !== undefined) clearTimeout(timeoutId);
    }
    const { data, error } = result;
    if (error || !data || typeof data !== "object" || Array.isArray(data)) {
      console.error(JSON.stringify({ event: "sahabat_runtime_snapshot_load_failed", reason: error?.code || (error ? "rpc_error" : "invalid_snapshot"), stale_cache: !!cached }));
      if (cached) return { ...cloneSnapshot(cached.snapshot), degraded: true };
      return defaultSahabatRuntimeSnapshot(now);
    }
    const record = data as Record<string, unknown>;
    const snapshot: SahabatRuntimeSnapshot = {
      control_plane: asRecord(record.control_plane ?? record.settings),
      chat_config: asRecord(record.chat_config), models: asRows(record.models),
      health: asRows(record.health), plugins: asRows(record.plugins), loadedAt: now, degraded: false,
    };
    const configuredTtl = Number(snapshot.control_plane.cache_ttl_seconds);
    const effectiveTtlMs = Number.isFinite(configuredTtl) && configuredTtl >= 0
      ? Math.min(configuredTtl * 1000, 300_000)
      : Math.max(0, Math.min(ttlMs, 300_000));
    cacheByClient.set(adminClient as object, { snapshot, expiresAt: now + effectiveTtlMs });
    return cloneSnapshot(snapshot);
  } catch (error) {
    console.error(JSON.stringify({ event: "sahabat_runtime_snapshot_load_failed", reason: error instanceof Error ? error.name : "unknown_error", stale_cache: !!cached }));
    if (cached) return { ...cached.snapshot, degraded: true };
    return defaultSahabatRuntimeSnapshot(now);
  }
}
