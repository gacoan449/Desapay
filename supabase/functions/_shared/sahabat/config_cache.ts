export interface SahabatRuntimeSnapshot {
  models?: Record<string, unknown>[];
  health?: Record<string, unknown>[];
  settings?: Record<string, unknown>;
  loadedAt: number;
  degraded?: boolean;
}

interface RpcClient {
  rpc: (
    fn: string,
    args?: Record<string, unknown>,
  ) => PromiseLike<{ data: unknown; error: { message?: string } | null }>;
}

interface CacheEntry {
  snapshot: SahabatRuntimeSnapshot;
  expiresAt: number;
}

const DEFAULT_TTL_MS = 30_000;
let cached: CacheEntry | null = null;

export function clearSahabatRuntimeCache(): void {
  cached = null;
}

export async function getSahabatRuntimeSnapshot(
  adminClient: RpcClient,
  ttlMs = DEFAULT_TTL_MS,
): Promise<SahabatRuntimeSnapshot> {
  const now = Date.now();
  if (cached && cached.expiresAt > now) {
    return cached.snapshot;
  }

  try {
    const { data, error } = await adminClient.rpc("get_ai_runtime_snapshot");
    if (error || !data || typeof data !== "object") {
      if (cached) {
        return { ...cached.snapshot, degraded: true };
      }
      return { loadedAt: now, degraded: true };
    }

    const record = data as Record<string, unknown>;
    const snapshot: SahabatRuntimeSnapshot = {
      models: Array.isArray(record.models)
        ? (record.models as Record<string, unknown>[])
        : undefined,
      health: Array.isArray(record.health)
        ? (record.health as Record<string, unknown>[])
        : undefined,
      settings:
        record.settings && typeof record.settings === "object"
          ? (record.settings as Record<string, unknown>)
          : undefined,
      loadedAt: now,
      degraded: false,
    };

    cached = {
      snapshot,
      expiresAt: now + Math.max(0, ttlMs),
    };
    return snapshot;
  } catch {
    if (cached) {
      return { ...cached.snapshot, degraded: true };
    }
    return { loadedAt: now, degraded: true };
  }
}
