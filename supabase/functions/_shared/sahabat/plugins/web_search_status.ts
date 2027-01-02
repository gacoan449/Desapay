import { isWebSearchConfigured } from "./access.ts";

export interface WebSearchStatus {
  available: boolean;
  connected: boolean;
  enabled: boolean;
  configured: boolean;
  status: string;
  code: string;
}

/** Shared server-derived status for the Plugin Hub and search endpoint. */
export function buildWebSearchStatus(
  pluginEnabled: boolean | null,
  jinaApiKey?: string,
  webSearchApiKey?: string,
): WebSearchStatus {
  const configured = isWebSearchConfigured(jinaApiKey, webSearchApiKey);
  const enabled = pluginEnabled === true;
  const available = enabled && configured;
  return {
    available,
    connected: available,
    enabled,
    configured,
    status: pluginEnabled === null
      ? "Belum terdaftar di plugin_registry"
      : !enabled
          ? "Nonaktif di server"
          : configured
          ? "Aktif / Terhubung"
          : "Secret pencarian belum dikonfigurasi di server",
    code: pluginEnabled === null
      ? "web_search_registry_missing"
      : !enabled
          ? "web_search_disabled"
          : configured
          ? "ok"
          : "web_search_not_configured",
  };
}
