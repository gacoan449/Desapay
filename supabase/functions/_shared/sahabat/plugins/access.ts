import type { ToolProviderAccessMap } from "./types.ts";
import { resolveToolProviderAccess } from "./access_resolver.ts";
function logDatabaseVerificationFailure(source: string, error: unknown): void {
  const code = error && typeof error === "object" && "code" in error
    ? String((error as { code?: unknown }).code || "db_error").slice(0, 32) : "db_error";
  console.error("tool provider access verification failed", { source, code });
}
async function connectorRequest(supabaseUrl: string, authorization: string, action: "connection_exists" | "status"): Promise<Record<string, unknown> | null> {
  const result = await fetch(supabaseUrl.replace(/\/+$/, "") + "/functions/v1/supabase-user-connector", {
    method: "POST", signal: AbortSignal.timeout(6000),
    headers: { "content-type": "application/json", authorization }, body: JSON.stringify({ action }),
  });
  if (!result.ok) {
    console.error("tool provider access verification failed", { source: "supabase_connector", status: result.status });
    return null;
  }
  const body = await result.json();
  return body && typeof body === "object" && !Array.isArray(body) ? body as Record<string, unknown> : null;
}
export function isWebSearchConfigured(jinaApiKey?: string, webSearchApiKey?: string): boolean {
  return Boolean(jinaApiKey?.trim() || webSearchApiKey?.trim());
}
export async function loadToolProviderAccess(db: any, uid: string, authorization: string, supabaseUrl: string): Promise<ToolProviderAccessMap> {
  if (!db || !uid) return resolveToolProviderAccess([], [], null, { integrations: true, registry: true, supabase: true });
  const [integrationResult, registryResult] = await Promise.all([
    db.from("user_integrations").select("provider,scopes,is_active,access_token").eq("user_id", uid),
    db.from("plugin_registry").select("provider,enabled,allow_mutations,required_scopes")
      .in("provider", ["github", "google_drive", "google_calendar", "google_gmail", "supabase_user", "web_search"]),
  ]);
  if (integrationResult.error) logDatabaseVerificationFailure("user_integrations", integrationResult.error);
  if (registryResult.error) logDatabaseVerificationFailure("plugin_registry", registryResult.error);
  const integrations = integrationResult.error ? [] : (integrationResult.data || []);
  const registry = registryResult.error ? [] : (registryResult.data || []);
  let supabaseStatus: Record<string, unknown> | null = null;
  let supabaseVerificationFailed = false;
  const supabasePlugin = registry.find((row: Record<string, unknown>) => row.provider === "supabase_user" && row.enabled === true);
  if (!registryResult.error && supabasePlugin) {
    if (!authorization || !supabaseUrl) {
      supabaseVerificationFailed = true;
    } else {
      try {
        const existence = await connectorRequest(supabaseUrl, authorization, "connection_exists");
        if (!existence) supabaseVerificationFailed = true;
        else if (existence.connected === true) {
          supabaseStatus = await connectorRequest(supabaseUrl, authorization, "status");
          if (!supabaseStatus) supabaseVerificationFailed = true;
        } else supabaseStatus = { connected: false };
      } catch {
        console.error("tool provider access verification failed", { source: "supabase_connector", reason: "unreachable_or_timeout" });
        supabaseVerificationFailed = true;
      }
    }
  }
  let webSearchConfigured = false;
  try {
    webSearchConfigured = isWebSearchConfigured(
      Deno.env.get("JINA_API_KEY"),
      Deno.env.get("WEB_SEARCH_API_KEY"),
    );
  } catch { webSearchConfigured = false; }
  return resolveToolProviderAccess(integrations, registry, supabaseStatus, {
    integrations: Boolean(integrationResult.error), registry: Boolean(registryResult.error), supabase: supabaseVerificationFailed,
  }, webSearchConfigured);
}
