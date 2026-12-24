export function normalizePinRequest(parsed: unknown): Record<string, unknown> | null {
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return null;
  const raw = parsed as Record<string, unknown>;
  const nested = raw.data && typeof raw.data === "object" && !Array.isArray(raw.data)
    ? raw.data as Record<string, unknown>
    : null;
  // The outer action is authoritative; payload fields may be nested or flat.
  return nested ? { ...nested, action: raw.action } : raw;
}
