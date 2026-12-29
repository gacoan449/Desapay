const DEFAULT_FALLBACK = "Terjadi kesalahan internal. Silakan coba lagi.";

const SENSITIVE_PATTERNS = [
  /Bearer\s+[A-Za-z0-9\-._~+/]+=*/gi,
  /(?:api[_-]?key|token|secret|password)\s*[:=]\s*['"]?[^\s'"]+['"]?/gi,
  /eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/g,
  /at\s+[^\n]+:\d+:\d+/g,
  /(?:\/[A-Za-z0-9_.-]+){3,}/g,
];

export function safeErrorMessage(
  err: unknown,
  fallback = DEFAULT_FALLBACK,
): string {
  const raw =
    err instanceof Error
      ? err.message
      : typeof err === "string"
        ? err
        : "";

  if (!raw) return fallback;

  let cleaned = raw.split(/\r?\n/, 1)[0]?.trim() ?? "";
  for (const pattern of SENSITIVE_PATTERNS) {
    cleaned = cleaned.replace(pattern, "[redacted]");
  }

  cleaned = cleaned.replace(/\s+/g, " ").trim();
  if (!cleaned || cleaned === "[redacted]") {
    return fallback;
  }

  return cleaned.length > 200 ? `${cleaned.slice(0, 197)}...` : cleaned;
}
