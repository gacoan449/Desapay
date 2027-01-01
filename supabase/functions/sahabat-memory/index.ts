import { createClient } from "npm:@supabase/supabase-js@2.49.1";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { isMissingMemorySchema, MAX_USER_MEMORIES, validateUserMemory } from "../_shared/sahabat/memory.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const db = SUPABASE_URL && SERVICE_KEY
  ? createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false, autoRefreshToken: false } })
  : null;

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: Record<string, unknown>, status = 200): Response {
  return Response.json(body, { status, headers: { ...CORS, "Cache-Control": "no-store" } });
}

async function verifiedUid(request: Request): Promise<string | null> {
  const token = request.headers.get("authorization")?.match(/^Bearer\s+(.+)$/i)?.[1] ?? "";
  const claims = await verifyFirebaseIdToken(token);
  return typeof claims?.sub === "string" && claims.sub.length > 0 ? claims.sub : null;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const uid = await verifiedUid(request).catch(() => null);
  if (!uid) return json({ error: "unauthorized" }, 401);
  if (!db) return json({ available: false, error: "memory_unavailable" }, 503);

  let body: Record<string, unknown>;
  try {
    const parsed = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return json({ error: "invalid_request" }, 400);
    body = parsed as Record<string, unknown>;
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  const action = body.action;
  if (action === "list") {
    const { data, error } = await db.from("sahabat_user_memories")
      .select("memory_key,content,updated_at").eq("user_id", uid)
      .order("updated_at", { ascending: false }).limit(MAX_USER_MEMORIES);
    if (error) {
      if (isMissingMemorySchema(error)) return json({ available: false, memories: [] });
      console.error("sahabat-memory list failed", error.code ?? "db_error");
      return json({ error: "memory_read_failed" }, 503);
    }
    return json({ available: true, memories: (data ?? []).map((row) => ({
      key: row.memory_key, content: row.content, updated_at: row.updated_at,
    })) });
  }

  if (action === "upsert") {
    const memory = validateUserMemory(body);
    if (!memory) return json({ error: "invalid_or_sensitive_memory" }, 400);
    const { count, error: countError } = await db.from("sahabat_user_memories")
      .select("id", { count: "exact", head: true }).eq("user_id", uid);
    if (countError) {
      if (isMissingMemorySchema(countError)) return json({ available: false, error: "memory_unavailable" }, 503);
      console.error("sahabat-memory count failed", countError.code ?? "db_error");
      return json({ error: "memory_write_failed" }, 503);
    }
    const { data: existing, error: existingError } = await db.from("sahabat_user_memories")
      .select("id").eq("user_id", uid).eq("memory_key", memory.key).maybeSingle();
    if (existingError) return json({ error: "memory_write_failed" }, 503);
    if (!existing && (count ?? 0) >= MAX_USER_MEMORIES) return json({ error: "memory_limit_reached", limit: MAX_USER_MEMORIES }, 409);
    const { error } = await db.from("sahabat_user_memories").upsert({
      user_id: uid, memory_key: memory.key, content: memory.content, updated_at: new Date().toISOString(),
    }, { onConflict: "user_id,memory_key" });
    if (error) {
      if (isMissingMemorySchema(error)) return json({ available: false, error: "memory_unavailable" }, 503);
      console.error("sahabat-memory upsert failed", error.code ?? "db_error");
      return json({ error: "memory_write_failed" }, 503);
    }
    return json({ available: true, saved: true, key: memory.key });
  }

  if (action === "delete") {
    const key = typeof body.key === "string" ? body.key.trim() : "";
    if (!key || key.length > 64) return json({ error: "invalid_memory_key" }, 400);
    const { error } = await db.from("sahabat_user_memories").delete()
      .eq("user_id", uid).eq("memory_key", key);
    if (error) {
      if (isMissingMemorySchema(error)) return json({ available: false, error: "memory_unavailable" }, 503);
      console.error("sahabat-memory delete failed", error.code ?? "db_error");
      return json({ error: "memory_delete_failed" }, 503);
    }
    return json({ available: true, deleted: true, key });
  }

  return json({ error: "unsupported_action" }, 400);
});
