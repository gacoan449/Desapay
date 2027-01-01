import type { ProviderKind } from "./types.ts";

// Conservative cross-generation ceilings. These are intentionally below the
// largest advertised model limits to avoid invalid requests on older/variant
// deployments; registry caps may reduce them further but never raise them.
const PROVIDER_HARD_CAP: Record<ProviderKind, number> = {
  google_gemini: 8192,
  openai: 8192,
  anthropic: 8192,
};
const SAFE_FALLBACK = 2048;

export function normalizeProviderOutputTokens(
  provider: ProviderKind,
  model: string,
  requested: unknown,
  registryCap?: unknown,
): number {
  // Model-specific overrides can be added here when a verified API limit is
  // available. The provider ceiling remains the conservative fallback.
  const modelId = String(model || "").toLowerCase();
  const modelCap = provider === "google_gemini" && modelId.startsWith("gemma-") ? 8192 : PROVIDER_HARD_CAP[provider];
  const hardCap = Math.min(PROVIDER_HARD_CAP[provider], modelCap);
  const parsed = typeof requested === "number" ? requested : Number(requested);
  const safeRequested = Number.isFinite(parsed) && parsed > 0
    ? Math.max(1, Math.floor(parsed))
    : SAFE_FALLBACK;
  const registry = typeof registryCap === "number" ? registryCap : Number(registryCap);
  const safeRegistry = registryCap !== null && registryCap !== undefined &&
      Number.isFinite(registry) && registry > 0
    ? Math.max(1, Math.floor(registry))
    : hardCap;
  return Math.max(1, Math.min(safeRequested, safeRegistry, hardCap));
}
