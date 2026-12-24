import { decodeDocument, getDocument } from "./firestore_rest.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
type Json = Record<string, unknown>;

function serviceHeaders(): Headers {
  if (!SERVICE_KEY) throw new Error("wallet_backend_not_configured");
  return new Headers({
    apikey: SERVICE_KEY,
    authorization: `Bearer ${SERVICE_KEY}`,
    "content-type": "application/json",
  });
}

function normalizeAccountStatus(value: unknown): "active" | "suspended" | "pending" | "closed" {
  if (value === null || value === undefined || value === "") return "active";
  const status = String(value).trim().toLowerCase();
  if (["aktif", "active"].includes(status)) return "active";
  if (["suspended", "nonaktif", "non-aktif", "ditangguhkan", "blocked", "banned"].includes(status)) return "suspended";
  if (["closed", "ditutup"].includes(status)) return "closed";
  if (["pending", "menunggu"].includes(status)) return "pending";
  return "pending";
}

async function accountExists(uid: string): Promise<boolean> {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("wallet_backend_not_configured");
  const url = new URL(`${SUPABASE_URL}/rest/v1/accounts`);
  url.searchParams.set("user_id", `eq.${uid}`);
  url.searchParams.set("select", "user_id");
  url.searchParams.set("limit", "1");
  const response = await fetch(url, { headers: serviceHeaders() });
  const rows = await response.json().catch(() => null);
  if (!response.ok || !Array.isArray(rows)) throw new Error("wallet_account_lookup_failed");
  return rows.length > 0;
}

/**
 * Lazily imports the authenticated user's exact legacy Firestore Rupiah balance.
 * Existing PostgreSQL accounts are never overwritten. Missing/corrupt balances fail closed.
 */
export async function bootstrapLegacyWalletAccount(uid: string): Promise<Json> {
  const cleanUid = uid.trim();
  if (!cleanUid || cleanUid.length > 128) throw new Error("invalid_user");
  if (await accountExists(cleanUid)) return { success: true, outcome: "ALREADY_EXISTS" };

  const doc = await getDocument(`users/${encodeURIComponent(cleanUid)}`);
  if (!doc) throw new Error("legacy_wallet_user_not_found");
  const user = decodeDocument(doc);
  const balance = user.balance;
  if (typeof balance !== "number" || !Number.isSafeInteger(balance) || balance < 0 || balance > 9_000_000_000_000_000) {
    throw new Error("legacy_wallet_balance_invalid");
  }
  if (!doc.updateTime || !Number.isFinite(Date.parse(doc.updateTime))) {
    throw new Error("legacy_wallet_source_timestamp_missing");
  }

  const accountStatus = normalizeAccountStatus(user.status);
  const sourceHash = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(JSON.stringify({
      uid: cleanUid,
      balance,
      accountStatus,
      sourceUpdatedAt: doc.updateTime,
    })),
  );
  const sourceHashHex = Array.from(new Uint8Array(sourceHash), (byte) => byte.toString(16).padStart(2, "0")).join("");

  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/import_legacy_wallet_account`, {
    method: "POST",
    headers: serviceHeaders(),
    body: JSON.stringify({
      p_user_id: cleanUid,
      p_balance: balance,
      p_account_status: accountStatus,
      p_source_updated_at: doc.updateTime,
      p_source_hash: sourceHashHex,
    }),
  });
  const result = await response.json().catch(() => null);
  if (!response.ok) {
    const message = typeof result?.message === "string" ? result.message : "legacy_wallet_import_failed";
    throw new Error(/^[a-z0-9_]{1,80}$/.test(message) ? message : "legacy_wallet_import_failed");
  }
  console.info("[wallet-bootstrap] legacy account checked", {
    outcome: typeof result?.outcome === "string" ? result.outcome : "UNKNOWN",
  });
  return result as Json;
}
