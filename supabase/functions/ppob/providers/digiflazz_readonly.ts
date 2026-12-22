import { createHash } from "node:crypto";

export type DigiflazzReadOnlyKind = "price_list" | "balance";
export type DigiflazzCredentials = { username: string; apiKey: string; baseUrl?: string };
export type DigiflazzJson = Record<string, unknown>;

export class DigiflazzProviderError extends Error {
  constructor(readonly code: string) {
    super(code);
    this.name = "DigiflazzProviderError";
  }
}

const ENDPOINTS: Record<DigiflazzReadOnlyKind, { path: string; cmd: string; suffix: string }> = {
  price_list: { path: "price-list", cmd: "prepaid", suffix: "pricelist" },
  balance: { path: "cek-saldo", cmd: "deposit", suffix: "depo" },
};

export function digiflazzSignature(username: string, apiKey: string, suffix: string): string {
  if (!username.trim() || !apiKey || !suffix) throw new DigiflazzProviderError("credentials_missing");
  return createHash("md5").update(username + apiKey + suffix, "utf8").digest("hex");
}

/**
 * Read-only adapter for Digiflazz catalog and deposit-balance endpoints.
 * Credentials and transport are injected so CI can use deterministic mocks.
 * This module deliberately has no transaction/deposit-ticket submission method.
 */
export async function requestDigiflazzReadOnly(
  kind: DigiflazzReadOnlyKind,
  credentials: DigiflazzCredentials,
  fetcher: typeof fetch = fetch,
): Promise<DigiflazzJson> {
  const endpoint = ENDPOINTS[kind];
  if (!endpoint) throw new DigiflazzProviderError("unsupported_operation");
  const username = credentials.username.trim();
  const apiKey = credentials.apiKey;
  const sign = digiflazzSignature(username, apiKey, endpoint.suffix);
  let response: Response;
  try {
    response = await fetcher(`${(credentials.baseUrl || "https://api.digiflazz.com/v1").replace(/\/$/, "")}/${endpoint.path}`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ cmd: endpoint.cmd, username, sign }),
    });
  } catch {
    throw new DigiflazzProviderError("provider_network_error");
  }
  if (!response.ok) throw new DigiflazzProviderError(`provider_http_${response.status}`);
  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    throw new DigiflazzProviderError("provider_invalid_json");
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    throw new DigiflazzProviderError("provider_invalid_payload");
  }
  const data = (payload as DigiflazzJson).data;
  if (kind === "price_list" && !Array.isArray(data)) {
    throw new DigiflazzProviderError("provider_invalid_price_list");
  }
  if (kind === "balance" && (!data || typeof data !== "object" || Array.isArray(data))) {
    throw new DigiflazzProviderError("provider_invalid_balance");
  }
  return payload as DigiflazzJson;
}
