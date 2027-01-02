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
  pluginEnabled: boolean,
  jinaApiKey?: string,
  webSearchApiKey?: string,
): WebSearchStatus {
  const configured = isWebSearchConfigured(jinaApiKey, webSearchApiKey);
  const available = pluginEnabled && configured;
  return {
    available,
    connected: available,
    enabled: pluginEnabled,
    configured,
    status: !pluginEnabled
      ? "Nonaktif di server"
      : configured
          ? "Aktif / Terhubung"
          : "Secret pencarian belum dikonfigurasi di server",
    code: !pluginEnabled
      ? "web_search_disabled"
      : configured
          ? "ok"
          : "web_search_not_configured",
  };
}
