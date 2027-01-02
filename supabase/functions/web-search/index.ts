import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { runSourcedWebSearch } from "../_shared/sahabat/plugins/web_search.ts";
import { buildWebSearchStatus } from "../_shared/sahabat/plugins/web_search_status.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};
const json = (value: unknown, status = 200) =>
  new Response(JSON.stringify(value), { status, headers: cors });

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (request.method !== "POST") {
    return json({ available: false, code: "method_not_allowed" }, 405);
  }

  try {
    const bearer = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") ?? "";
    const claims = await verifyFirebaseIdToken(bearer);
    if (!claims?.sub) return json({ available: false, code: "unauthorized" }, 401);

    const rawBody = await request.json().catch(() => ({}));
    const body = rawBody && typeof rawBody === "object" && !Array.isArray(rawBody)
      ? rawBody as Record<string, unknown>
      : {};
    const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    if (!supabaseUrl || !serviceKey) {
      return json({
        available: false,
        connected: false,
        status: "Status server belum dapat diverifikasi",
        code: "web_search_policy_unavailable",
      }, 503);
    }

    const admin = createClient(supabaseUrl, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: plugin, error } = await admin
      .from("plugin_registry")
      .select("enabled")
      .eq("provider", "web_search")
      .maybeSingle();
    if (error) {
      return json({
        available: false,
        connected: false,
        status: "Status server belum dapat diverifikasi",
        code: "web_search_policy_unavailable",
      }, 503);
    }

    const readiness = buildWebSearchStatus(
      typeof plugin?.enabled === "boolean" ? plugin.enabled : null,
      Deno.env.get("JINA_API_KEY"),
      Deno.env.get("WEB_SEARCH_API_KEY"),
    );

    // This branch is read-only and intentionally returns HTTP 200 for a verified
    // disabled/missing-secret state so the Plugin Hub can display the real reason.
    if (body.action === "status") return json(readiness);

    const query = typeof body.query === "string" ? body.query.trim().slice(0, 500) : "";
    if (query.length < 2) {
      return json({
        available: false,
        code: "invalid_query",
        results: [],
        citations: [],
        tainted: false,
      }, 400);
    }
    if (!readiness.available) {
      return json({
        available: false,
        code: readiness.code,
        results: [],
        citations: [],
        tainted: false,
      }, readiness.code === "web_search_disabled" ? 403 : 503);
    }

    const result = await runSourcedWebSearch({
      enabled: readiness.enabled,
      endpoint: Deno.env.get("WEB_SEARCH_API_ENDPOINT") || "https://s.jina.ai/",
      secret: Deno.env.get("JINA_API_KEY") || Deno.env.get("WEB_SEARCH_API_KEY") || "",
      query,
    });
    console.info("web-search diagnostics", {
      status: result.status,
      rawCount: result.rawCount,
      validCount: result.validCount,
      droppedCount: result.droppedCount,
    });
    return json(result, result.available ? 200 : 503);
  } catch (error) {
    console.error("web-search", error);
    return json({
      available: false,
      connected: false,
      code: "web_search_provider_error",
      results: [],
      citations: [],
      tainted: false,
    }, 503);
  }
});
