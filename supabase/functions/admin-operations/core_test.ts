import {
  ADMIN_ROLE_VALUES,
  buildNextCustomClaims,
  parseAuditCursor,
  sanitizeAuditValue,
  sameClaims,
} from "./core.ts";

Deno.test("role changes preserve unrelated claims and Supabase authenticated role", () => {
  const next = buildNextCustomClaims({ customFlag: "keep", adminRole: "cs", admin: true }, "finance");
  if (next.customFlag !== "keep" || next.role !== "authenticated" ||
      next.adminRole !== "finance" || next.admin !== true) {
    throw new Error("role claims were not preserved");
  }
});

Deno.test("demotion to user removes only admin claims", () => {
  const next = buildNextCustomClaims({ customFlag: "keep", adminRole: "ops", admin: true }, "user");
  if (next.customFlag !== "keep" || next.role !== "authenticated" ||
      "adminRole" in next || "admin" in next) throw new Error("admin claims were not removed safely");
});

Deno.test("only known admin roles are accepted", () => {
  if (!ADMIN_ROLE_VALUES.has("super_admin") || ADMIN_ROLE_VALUES.has("root")) {
    throw new Error("role allow-list is invalid");
  }
  let rejected = false;
  try { buildNextCustomClaims({}, "root"); } catch { rejected = true; }
  if (!rejected) throw new Error("unknown role was accepted");
});

Deno.test("audit cursor encodes timestamp and document reference", () => {
  const cursor = parseAuditCursor({ createdAtMs: 1_797_000_000_000, id: "audit-123" },
    "https://firestore.googleapis.com/v1/projects/desapay-9918f/databases/(default)/documents");
  if (!cursor || cursor.startAfterValues.length !== 2 ||
      !("timestampValue" in cursor.startAfterValues[0]) ||
      !String(cursor.startAfterValues[1].referenceValue).endsWith("/audit_logs/audit-123")) {
    throw new Error("audit cursor was not encoded correctly");
  }
});

Deno.test("audit cursor rejects unsafe IDs and malformed values", () => {
  for (const value of [
    { createdAtMs: 0, id: "a" },
    { createdAtMs: 1, id: "../bad" },
    { createdAtMs: 1, id: "" },
  ]) {
    let rejected = false;
    try { parseAuditCursor(value, "https://example.test"); } catch { rejected = true; }
    if (!rejected) throw new Error("invalid audit cursor was accepted");
  }
});

Deno.test("audit sanitizer redacts secrets and bounds depth and strings", () => {
  const value = sanitizeAuditValue({
    pin: "123456",
    nested: { apiKey: "hidden", ok: "visible" },
    long: "x".repeat(600),
  }) as Record<string, unknown>;
  const nested = value.nested as Record<string, unknown>;
  if (value.pin !== "[REDACTED]" || nested.apiKey !== "[REDACTED]" ||
      nested.ok !== "visible" || String(value.long).length !== 500) {
    throw new Error("audit sanitizer failed");
  }
});

Deno.test("custom claim comparison is key-order independent", () => {
  if (!sameClaims({ adminRole: "ops", role: "authenticated" }, { role: "authenticated", adminRole: "ops" })) {
    throw new Error("equivalent custom claims were treated as different");
  }
  if (sameClaims({ adminRole: "ops" }, { adminRole: "finance" })) {
    throw new Error("different custom claims were treated as equal");
  }
});
