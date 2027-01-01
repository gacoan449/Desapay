import type { ToolProvider, ToolProviderAccess, ToolProviderAccessMap } from "./types.ts";
type IntegrationRow = { provider?: unknown; scopes?: unknown; is_active?: unknown; access_token?: unknown };
type RegistryRow = { provider?: unknown; enabled?: unknown; allow_mutations?: unknown; required_scopes?: unknown };
export interface ToolAccessVerificationFailures { integrations?: boolean; registry?: boolean; supabase?: boolean; }
function stringArray(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === "string") : [];
}
export function resolveToolProviderAccess(
  integrations: readonly IntegrationRow[], registryRows: readonly RegistryRow[],
  supabaseStatus: Record<string, unknown> | null, failures: ToolAccessVerificationFailures = {}, webSearchConfigured = false,
): ToolProviderAccessMap {
  const integrationByProvider = new Map(integrations.filter((row) => typeof row.provider === "string").map((row) => [String(row.provider), row]));
  const registryByProvider = new Map(registryRows.filter((row) => typeof row.provider === "string").map((row) => [String(row.provider), row]));
  const mapping: Array<{ provider: ToolProvider; key: string }> = [
    { provider: "github", key: "github" }, { provider: "google_drive", key: "google_drive" },
    { provider: "google_calendar", key: "google_calendar" }, { provider: "google_gmail", key: "google_gmail" },
    { provider: "supabase", key: "supabase_user" }, { provider: "web_search", key: "web_search" },
  ];
  const result: ToolProviderAccessMap = {};
  for (const { provider, key } of mapping) {
    const plugin = registryByProvider.get(key);
    const row = provider === "supabase" || provider === "web_search" ? undefined : integrationByProvider.get(key);
    const registryVerificationFailed = failures.registry === true;
    const providerVerificationFailed = provider === "supabase"
      ? failures.supabase === true || supabaseStatus?.verification_failed === true
      : provider === "web_search" ? false : failures.integrations === true;
    const accountOwned = provider === "supabase" ? supabaseStatus?.connected === true : provider === "web_search" ? true : row !== undefined;
    const enabled = plugin?.enabled === true;
    const scopes = provider === "supabase" ? stringArray(supabaseStatus?.granted_scopes) : provider === "web_search" ? [] : stringArray(row?.scopes);
    const requiredScopes = stringArray(plugin?.required_scopes);
    const tokenPresent = typeof row?.access_token === "string" && row.access_token.length > 0;
    const scopeVerified = provider === "supabase" ? supabaseStatus?.scope_verified === true : true;
    const connected = provider === "supabase"
      ? supabaseStatus?.connected === true && typeof supabaseStatus?.project_ref === "string" && !!supabaseStatus.project_ref
      : provider === "web_search" ? webSearchConfigured : row?.is_active === true && tokenPresent;
    let unavailableReason: string | undefined;
    let verificationStatus: ToolProviderAccess["verificationStatus"];
    if (registryVerificationFailed) { unavailableReason = "verification_failed"; verificationStatus = "verification_failed"; }
    else if (!plugin) { unavailableReason = "plugin_registry_entry_missing"; verificationStatus = "disabled"; }
    else if (!enabled) { unavailableReason = "plugin_disabled"; verificationStatus = "disabled"; }
    else if (providerVerificationFailed) { unavailableReason = "verification_failed"; verificationStatus = "verification_failed"; }
    else if (!accountOwned) { unavailableReason = "integration_not_connected"; verificationStatus = "not_connected"; }
    else if (provider === "supabase" && supabaseStatus?.connected === true && !supabaseStatus.project_ref) {
      unavailableReason = "project_not_selected"; verificationStatus = "project_not_selected";
    } else if (provider === "supabase" && scopeVerified && supabaseStatus?.database_read !== true) {
      unavailableReason = "insufficient_scopes"; verificationStatus = "reauthorization_required";
    } else if (!connected) { unavailableReason = provider === "web_search" ? "server_secret_missing" : "integration_not_connected_or_inactive"; verificationStatus = "not_connected"; }
    else verificationStatus = "connected";
    const access: ToolProviderAccess = {
      connected, enabled, accountOwned, scopes, requiredScopes,
      allowMutations: plugin?.allow_mutations === true, verificationStatus,
      ...(provider === "supabase" ? { scopeVerified,
        ...(typeof supabaseStatus?.project_ref === "string" ? { projectRef: supabaseStatus.project_ref } : {}) } : {}),
      ...(unavailableReason ? { unavailableReason } : {}),
    };
    result[provider] = access;
  }
  return result;
}
