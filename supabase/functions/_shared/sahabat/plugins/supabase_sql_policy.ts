import { isConservativeReadOnlySql } from "./policy.ts";

export function isAllowedSupabaseReadSql(query: string): boolean {
  return isConservativeReadOnlySql(query);
}

export function classifySupabaseWrite(query: string): {
  ok: boolean;
  risk: "normal" | "dangerous";
  reason?: string;
} {
  const q = query.trim();
  if (!q || q.length > 12_000 || q.includes("\0") || /--|\/\*|\*\//.test(q)) {
    return { ok: false, risk: "dangerous", reason: "invalid_or_oversized_sql" };
  }
  const normalized = q.replace(/;\s*$/, "").trim();
  if (normalized.includes(";")) return { ok: false, risk: "dangerous", reason: "multiple_statements_not_allowed" };
  if (/^\s*(select|with|show|explain)\b/i.test(normalized)) return { ok: false, risk: "dangerous", reason: "use_read_only_query_tool" };
  const allowed = /^(insert\s+into|update|delete\s+from|create\s+(table|index|unique\s+index)|alter\s+table|drop\s+(table|index)|truncate\s+table)\b/i;
  if (!allowed.test(normalized)) return { ok: false, risk: "dangerous", reason: "statement_type_not_allowed" };
  if (/\b(grant|revoke|do|call|copy|vacuum|refresh|create\s+(role|user|extension|function|procedure|trigger|policy)|alter\s+(role|user|system)|set\s+role)\b/i.test(normalized)) {
    return { ok: false, risk: "dangerous", reason: "privilege_or_server_operation_blocked" };
  }
  const dangerous = /^\s*(drop|truncate|delete)\b/i.test(normalized) ||
    (/^\s*update\b/i.test(normalized) && !/\bwhere\b/i.test(normalized)) ||
    (/^\s*alter\s+table\b/i.test(normalized) && /\b(drop|type|rename)\b/i.test(normalized));
  return { ok: true, risk: dangerous ? "dangerous" : "normal" };
}
