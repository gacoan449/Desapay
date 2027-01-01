import type { ToolProvider, ToolProviderAccess, ToolProviderAccessMap } from "./types.ts";

type IntegrationRow = {
  provider?: unknown;
  scopes?: unknown;
  is_active?: unknown;
  access_token?: unknown;
};
type RegistryRow = {
  provider?: unknown;
  enabled?: unknown;
  allow_mutations?: unknown;
  required_scopes?: unknown;
};

function stringArray(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === "string") : [];
}

export function resolveToolProviderAccess(
  integrations: readonly IntegrationRow[],
  registryRows: readonly RegistryRow[],
  supabaseStatus: Record<string, unknown> | null,
): ToolProviderAccessMap {
  const integrationByProvider = new Map(
    integrations.filter((row) => typeof row.provider === "string").map((row) => [String(row.provider), row]),
  );
  const registryByProvider = new Map(
    registryRows.filter((row) => typeof row.provider === "string").map((row) => [String(row.provider), row]),
  );
  const mapping: Array<{ provider: ToolProvider; key: string }> = [
    { provider: "github", key: "github" },
    { provider: "google_drive", key: "google_drive" },
    { provider: "google_calendar", key: "google_calendar" },
    { provider: "google_gmail", key: "google_gmail" },
    { provider: "supabase", key: "supabase_user" },
  ];
  const result: ToolProviderAccessMap = {};
  for (const { provider, key } of mapping) {
    const plugin = registryByProvider.get(key);
    const row = provider === "supabase" ? undefined : integrationByProvider.get(key);
    const accountOwned = provider === "supabase" ? supabaseStatus?.connected === true : row !== undefined;
    const enabled = plugin?.enabled === true;
    const scopes = provider === "supabase"
      ? stringArray(supabaseStatus?.granted_scopes)
      : stringArray(row?.scopes);
    const requiredScopes = stringArray(plugin?.required_scopes);
    const tokenPresent = typeof row?.access_token === "string" && row.access_token.length > 0;
    const connected = provider === "supabase"
      ? supabaseStatus?.connected === true && supabaseStatus?.database_read === true &&
        typeof supabaseStatus?.project_ref === "string" && !!supabaseStatus.project_ref
      : row?.is_active === true && tokenPresent;
    let unavailableReason: string | undefined;
    if (!plugin) unavailableReason = "plugin_registry_entry_missing";
    else if (!enabled) unavailableReason = "plugin_disabled";
    else if (!accountOwned) unavailableReason = "integration_not_owned_or_unverified";
    else if (provider === "supabase" && supabaseStatus?.connected === true && supabaseStatus.database_read !== true) {
      unavailableReason = "insufficient_scopes";
    } else if (provider === "supabase" && supabaseStatus?.connected === true && !supabaseStatus.project_ref) {
      unavailableReason = "project_not_selected";
    } else if (!connected) unavailableReason = "integration_not_connected_or_inactive";

    const access: ToolProviderAccess = {
      connected,
      enabled,
      accountOwned,
      scopes,
      requiredScopes,
      allowMutations: plugin?.allow_mutations === true,
      ...(unavailableReason ? { unavailableReason } : {}),
    };
    result[provider] = access;
  }
  return result;
}
