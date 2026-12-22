export const ADMIN_ROLE_VALUES = new Set([
  "super_admin", "finance", "cs", "marketing", "ops", "user",
]);

export function buildNextCustomClaims(previous: Record<string, unknown>, role: string): Record<string, unknown> {
  if (!ADMIN_ROLE_VALUES.has(role)) throw new Error("invalid_role");
  const next: Record<string, unknown> = { ...previous, role: "authenticated" };
  if (role === "user") {
    delete next.adminRole;
    delete next.admin;
  } else {
    next.adminRole = role;
    next.admin = true;
  }
  return next;
}

export function parseAuditCursor(
  input: unknown,
  dbRoot: string,
): { createdAtMs: number; id: string; startAfterValues: Array<Record<string, unknown>> } | null {
  if (input === null || input === undefined) return null;
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new Error("invalid_audit_cursor");
  const cursor = input as Record<string, unknown>;
  const createdAtMs = Number(cursor.createdAtMs);
  const id = typeof cursor.id === "string" ? cursor.id.trim() : "";
  if (!Number.isFinite(createdAtMs) || createdAtMs <= 0 || !id || id.length > 1500 || id.includes("/")) {
    throw new Error("invalid_audit_cursor");
  }
  return {
    createdAtMs,
    id,
    startAfterValues: [
      { timestampValue: new Date(createdAtMs).toISOString() },
      { referenceValue: `${dbRoot}/audit_logs/${encodeURIComponent(id)}` },
    ],
  };
}

export function sanitizeAuditValue(value: unknown, depth = 0): unknown {
  if (value === null || value === undefined) return value;
  if (depth > 4) return "[TRUNCATED]";
  if (typeof value === "string") return value.length > 500 ? value.slice(0, 500) : value;
  if (typeof value === "number" || typeof value === "boolean") return value;
  if (Array.isArray(value)) return value.slice(0, 20).map((item) => sanitizeAuditValue(item, depth + 1));
  if (typeof value === "object") {
    const output: Record<string, unknown> = {};
    for (const [key, child] of Object.entries(value as Record<string, unknown>).slice(0, 80)) {
      output[key] = /password|pin|token|secret|apikey|api_key|ktp|selfie|photo|image|file|credential/i.test(key)
        ? "[REDACTED]" : sanitizeAuditValue(child, depth + 1);
    }
    return output;
  }
  return String(value);
}

function stableJsonValue(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(stableJsonValue);
  if (value && typeof value === "object") {
    return Object.fromEntries(Object.entries(value as Record<string, unknown>)
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([key, child]) => [key, stableJsonValue(child)]));
  }
  return value;
}
export function sameClaims(left: Record<string, unknown>, right: Record<string, unknown>): boolean {
  return JSON.stringify(stableJsonValue(left)) === JSON.stringify(stableJsonValue(right));
}


export function mapAdminProduct(id: string, value: unknown): Record<string, unknown> {
  const product = value && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown> : {};
  const text = (v: unknown) => typeof v === "string" || typeof v === "number" || typeof v === "boolean"
    ? String(v) : "";
  const price = product.price;
  return {
    sku: id,
    name: text(product.product_name || product.productName || product.name),
    category: text(product.category),
    brand: text(product.brand),
    price: typeof price === "number" && Number.isSafeInteger(price) ? price : null,
    status: text(product.seller_product_status || product.buyer_product_status || product.status),
  };
}
