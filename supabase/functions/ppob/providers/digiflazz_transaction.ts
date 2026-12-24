import { createHash } from "node:crypto";

export type DigiflazzTransactionCredentials = {
  username: string;
  apiKey: string;
  baseUrl?: string;
};

export type DigiflazzTransactionInput = {
  buyerSkuCode: string;
  customerNo: string;
  refId: string;
  testing?: boolean;
};

export type DigiflazzSubmissionResult = {
  outcome: "SUCCESS" | "FAILED" | "PENDING" | "UNKNOWN";
  providerStatus: string | null;
  providerReference: string | null;
  serialNumber: string | null;
  message: string | null;
  raw: Record<string, unknown> | null;
};

/**
 * Submit exactly one Digiflazz request. Never retries automatically.
 * A network/5xx/invalid-response outcome is UNKNOWN because the provider may
 * already have accepted the request. Callers must retain the reservation and
 * reconcile by ref_id rather than submitting again.
 */
export async function submitDigiflazzTransaction(
  credentials: DigiflazzTransactionCredentials,
  input: DigiflazzTransactionInput,
  fetcher: typeof fetch = fetch,
): Promise<DigiflazzSubmissionResult> {
  const username = credentials.username.trim();
  const apiKey = credentials.apiKey;
  const buyerSkuCode = input.buyerSkuCode.trim();
  const customerNo = input.customerNo.trim();
  const refId = input.refId.trim();

  if (!username || !apiKey) throw new Error("credentials_missing");
  if (!buyerSkuCode || buyerSkuCode.length > 100 ||
      !customerNo || customerNo.length > 100 ||
      !/^[A-Za-z0-9_-]{8,180}$/.test(refId)) {
    throw new Error("invalid_transaction_input");
  }

  const sign = createHash("md5")
    .update(username + apiKey + refId, "utf8")
    .digest("hex");
  let response: Response;
  try {
    response = await fetcher(`${(credentials.baseUrl || "https://api.digiflazz.com/v1").replace(/\/$/, "")}/transaction`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        cmd: "topup",
        username,
        buyer_sku_code: buyerSkuCode,
        customer_no: customerNo,
        ref_id: refId,
        sign,
        ...(input.testing === true ? { testing: true } : {}),
      }),
    });
  } catch {
    return unknownResult("provider_transport_unknown");
  }

  // A server error can happen after the provider has accepted the request.
  if (response.status >= 500) return unknownResult("provider_http_ambiguous");
  if (!response.ok) {
    return {
      outcome: "FAILED",
      providerStatus: null,
      providerReference: null,
      serialNumber: null,
      message: `provider_http_${response.status}`,
      raw: null,
    };
  }

  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    return unknownResult("provider_invalid_response_unknown");
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return unknownResult("provider_invalid_payload_unknown");
  }
  const root = payload as Record<string, unknown>;
  const data = root.data;
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    return unknownResult("provider_missing_data_unknown");
  }
  const item = data as Record<string, unknown>;
  const status = typeof item.status === "string" ? item.status.trim().toUpperCase() : "";
  const outcome = status === "SUKSES" ? "SUCCESS"
    : status === "GAGAL" ? "FAILED"
    : "PENDING";
  return {
    outcome,
    providerStatus: status || null,
    providerReference: stringOrNull(item.ref_id) ?? stringOrNull(item.reference),
    serialNumber: stringOrNull(item.sn),
    message: stringOrNull(item.message),
    raw: item,
  };
}

function stringOrNull(value: unknown): string | null {
  return typeof value === "string" && value.trim() ? value.trim().slice(0, 500) : null;
}

function unknownResult(message: string): DigiflazzSubmissionResult {
  return {
    outcome: "UNKNOWN",
    providerStatus: null,
    providerReference: null,
    serialNumber: null,
    message,
    raw: null,
  };
}


/**
 * Read-only status lookup for a previously submitted ref_id.
 * This never submits a new topup and is safe to retry as a read operation.
 */
export async function lookupDigiflazzTransaction(
  credentials: DigiflazzTransactionCredentials,
  input: DigiflazzTransactionInput,
  fetcher: typeof fetch = fetch,
): Promise<DigiflazzSubmissionResult> {
  const username = credentials.username.trim();
  const apiKey = credentials.apiKey;
  const buyerSkuCode = input.buyerSkuCode.trim();
  const customerNo = input.customerNo.trim();
  const refId = input.refId.trim();
  if (!username || !apiKey) throw new Error("credentials_missing");
  if (!buyerSkuCode || buyerSkuCode.length > 100 ||
      !customerNo || customerNo.length > 100 ||
      !/^[A-Za-z0-9_-]{8,180}$/.test(refId)) {
    throw new Error("invalid_transaction_input");
  }
  const sign = createHash("md5")
    .update(username + apiKey + "status" + refId, "utf8")
    .digest("hex");
  let response: Response;
  try {
    response = await fetcher(`${(credentials.baseUrl || "https://api.digiflazz.com/v1").replace(/\/$/, "")}/transaction`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        cmd: "status",
        username,
        buyer_sku_code: buyerSkuCode,
        customer_no: customerNo,
        ref_id: refId,
        sign,
      }),
    });
  } catch {
    return unknownResult("provider_status_transport_error");
  }
  if (!response.ok) return unknownResult(`provider_status_http_${response.status}`);
  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    return unknownResult("provider_status_invalid_json");
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return unknownResult("provider_status_invalid_payload");
  }
  const data = (payload as Record<string, unknown>).data;
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    return unknownResult("provider_status_missing_data");
  }
  const item = data as Record<string, unknown>;
  const status = typeof item.status === "string" ? item.status.trim().toUpperCase() : "";
  const outcome = status === "SUKSES" ? "SUCCESS"
    : status === "GAGAL" ? "FAILED"
    : status ? "PENDING" : "UNKNOWN";
  return {
    outcome,
    providerStatus: status || null,
    providerReference: stringOrNull(item.ref_id) ?? stringOrNull(item.reference),
    serialNumber: stringOrNull(item.sn),
    message: stringOrNull(item.message),
    raw: item,
  };
}
