import type { ToolProviderAccessMap } from "./types.ts";
import { resolveToolProviderAccess } from "./access_resolver.ts";

/**
 * Loads only the caller's server-side connection records. A provider is never
 * considered available from client-supplied flags, prompt text, or history.
 */
export async function loadToolProviderAccess(
  db: any,
  uid: string,
  authorization: string,
  supabaseUrl: string,
): Promise<ToolProviderAccessMap> {
  if (!db || !uid) return resolveToolProviderAccess([], [], null);
  const [integrationResult, registryResult] = await Promise.all([
    db.from("user_integrations")
      .select("provider,scopes,is_active,access_token")
      .eq("user_id", uid),
    db.from("plugin_registry")
      .select("provider,enabled,allow_mutations,required_scopes")
      .in("provider", ["github", "google_drive", "google_calendar", "google_gmail", "supabase_user"]),
  ]);

  const integrations = integrationResult.error ? [] : (integrationResult.data || []);
  const registry = registryResult.error ? [] : (registryResult.data || []);
  let supabaseStatus: Record<string, unknown> | null = null;
  const supabasePlugin = registry.find((row: Record<string, unknown>) =>
    row.provider === "supabase_user" && row.enabled === true
  );
  if (supabasePlugin && authorization && supabaseUrl) {
    try {
      const result = await fetch(
        supabaseUrl.replace(/\/+$/, "") + "/functions/v1/supabase-user-connector",
        {
          method: "POST",
          signal: AbortSignal.timeout(6000),
          headers: { "content-type": "application/json", authorization },
          body: JSON.stringify({ action: "status" }),
        },
      );
      if (result.ok) {
        const body = await result.json();
        if (body && typeof body === "object" && !Array.isArray(body)) {
          supabaseStatus = body as Record<string, unknown>;
        }
      }
    } catch {
      // Fail closed when the external OAuth vault cannot verify the connection.
    }
  }
  return resolveToolProviderAccess(integrations, registry, supabaseStatus);
}
