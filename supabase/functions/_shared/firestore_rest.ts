const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-staging";
const RESOURCE_ROOT = `projects/${PROJECT_ID}/databases/(default)/documents`;
const ROOT = `https://firestore.googleapis.com/v1/${RESOURCE_ROOT}`;

export function firestoreDocumentName(collection: string, id: string): string {
  return `${RESOURCE_ROOT}/${collection}/${id}`;
}

type Json = Record<string, any>;
type FirestoreDocument = {
  name: string;
  fields?: Record<string, unknown>;
  updateTime?: string;
};

function b64url(value: Uint8Array | string): string {
  const bytes = typeof value === "string" ? new TextEncoder().encode(value) : value;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

function pemBytes(pem: string): Uint8Array {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const binary = atob(body);
  return Uint8Array.from(binary, (character) => character.charCodeAt(0));
}

let cachedAccessToken: { value: string; expiresAt: number } | null = null;

async function googleAccessToken(): Promise<string> {
  if (cachedAccessToken && cachedAccessToken.expiresAt > Date.now() + 60_000) {
    return cachedAccessToken.value;
  }
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || Deno.env.get("FIREBASE_CS_SERVICE_ACCOUNT_JSON") || "";
  if (!raw) throw new Error("firebase_service_account_not_configured");
  const account = JSON.parse(raw);
  if (!account.client_email || !account.private_key) throw new Error("invalid_service_account");
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const body = b64url(JSON.stringify({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/datastore",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = `${head}.${body}`;
  const pkcs8 = pemBytes(account.private_key);
  const keyData = new ArrayBuffer(pkcs8.byteLength);
  new Uint8Array(keyData).set(pkcs8);
  const key = await crypto.subtle.importKey(
    "pkcs8", keyData,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned),
  ));
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${b64url(signature)}`,
    }),
  });
  if (!response.ok) throw new Error("google_oauth_failed");
  const token = await response.json();
  cachedAccessToken = { value: token.access_token, expiresAt: Date.now() + token.expires_in * 1000 };
  return token.access_token;
}

export function fromFirestore(value: any): any {
  if (!value) return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return value.doubleValue;
  if ("booleanValue" in value) return value.booleanValue;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("arrayValue" in value) return (value.arrayValue.values || []).map(fromFirestore);
  if ("mapValue" in value) {
    return Object.fromEntries(Object.entries(value.mapValue.fields || {})
      .map(([key, item]) => [key, fromFirestore(item)]));
  }
  return null;
}

export function decodeDocument(doc: FirestoreDocument): Json {
  return Object.fromEntries(Object.entries(doc.fields || {})
    .map(([key, value]) => [key, fromFirestore(value)]));
}

export function toFirestore(value: unknown): Record<string, unknown> {
  if (value === null) return { nullValue: null };
  if (typeof value === "string") {
    if (/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(value)) {
      return { timestampValue: value };
    }
    return { stringValue: value };
  }
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number" && Number.isInteger(value)) return { integerValue: String(value) };
  if (typeof value === "number") return { doubleValue: value };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(toFirestore) } };
  if (value && typeof value === "object") {
    return { mapValue: { fields: Object.fromEntries(
      Object.entries(value as Json).map(([key, item]) => [key, toFirestore(item)]),
    ) } };
  }
  return { stringValue: String(value) };
}

async function request(path: string, init: RequestInit = {}): Promise<any> {
  const token = await googleAccessToken();
  const response = await fetch(`${ROOT}/${path}`, {
    ...init,
    headers: {
      authorization: `Bearer ${token}`,
      "content-type": "application/json",
      ...(init.headers || {}),
    },
  });
  if (response.status === 404) return null;
  const responseText = await response.text();
  let payload: any = {};
  try {
    payload = responseText ? JSON.parse(responseText) : {};
  } catch {
    payload = { raw: responseText };
  }
  if (!response.ok) {
    // Keep Google's original error details in private Edge Function logs;
    // never include them in the client-facing error response.
    console.error("[firestore_rest] Google Firestore API error", {
      status: response.status,
      body: responseText.slice(0, 4000),
    });
    throw new Error(`firestore_http_${response.status}`);
  }
  return payload;
}

export async function beginTransaction(): Promise<string> {
  const data = await request(":beginTransaction", {
    method: "POST",
    body: JSON.stringify({ options: { readWrite: {} } }),
  });
  if (!data?.transaction) throw new Error("firestore_transaction_unavailable");
  return data.transaction;
}

export async function rollbackTransaction(transaction: string): Promise<void> {
  await request(":rollback", { method: "POST", body: JSON.stringify({ transaction }) });
}

export async function getDocument(path: string, transaction?: string): Promise<FirestoreDocument | null> {
  const suffix = transaction ? `?transaction=${encodeURIComponent(transaction)}` : "";
  return await request(`${path}${suffix}`) as FirestoreDocument | null;
}

export async function queryDocuments(
  collection: string,
  filters: Array<{ field: string; value: unknown; op?: string }>,
  limit = 100,
  transaction?: string,
  orderBy?: { field: string; direction?: "ASCENDING" | "DESCENDING" },
  cursor?: { startAt?: string; startAfter?: string; endAt?: string },
): Promise<FirestoreDocument[]> {
  const where = filters.length === 0 ? null : filters.length === 1
    ? { fieldFilter: { field: { fieldPath: filters[0].field }, op: filters[0].op || "EQUAL", value: toFirestore(filters[0].value) } }
    : {
      compositeFilter: {
        op: "AND",
        filters: filters.map((filter) => ({
          fieldFilter: { field: { fieldPath: filter.field }, op: filter.op || "EQUAL", value: toFirestore(filter.value) },
        })),
      },
    };
  const structuredQuery: Record<string, unknown> = {
    from: [{ collectionId: collection }],
    limit,
  };
  if (where) structuredQuery.where = where;
  if (orderBy) structuredQuery.orderBy = [{ field: { fieldPath: orderBy.field }, direction: orderBy.direction || "ASCENDING" }];
  const documentCursor = (id: string, before: boolean) => ({ values: [{ referenceValue: firestoreDocumentName(collection, id) }], before });
  if (cursor?.startAt) structuredQuery.startAt = documentCursor(cursor.startAt, true);
  if (cursor?.startAfter) structuredQuery.startAt = documentCursor(cursor.startAfter, false);
  if (cursor?.endAt) structuredQuery.endAt = documentCursor(cursor.endAt, false);
  const body: Record<string, unknown> = { structuredQuery };
  if (transaction) body.transaction = transaction;
  const rows = await request(":runQuery", { method: "POST", body: JSON.stringify(body) });
  return (Array.isArray(rows) ? rows : [])
    .map((row) => row.document)
    .filter((doc): doc is FirestoreDocument => Boolean(doc));
}

export function documentId(doc: FirestoreDocument): string {
  return doc.name.split("/").pop() || "";
}

export function updateWrite(
  collection: string,
  id: string,
  data: Json,
  updateTime: string,
  deleteFields: string[] = [],
): Json {
  const fields = Object.fromEntries(Object.entries(data).map(([key, value]) => [key, toFirestore(value)]));
  return {
    update: { name: firestoreDocumentName(collection, id), fields },
    updateMask: { fieldPaths: [...new Set([...Object.keys(data), ...deleteFields])] },
    currentDocument: { updateTime },
  };
}

export function createWrite(collection: string, id: string, data: Json): Json {
  const fields = Object.fromEntries(Object.entries(data).map(([key, value]) => [key, toFirestore(value)]));
  return {
    update: { name: firestoreDocumentName(collection, id), fields },
    currentDocument: { exists: false },
  };
}

export async function commitTransaction(transaction: string, writes: Json[]): Promise<void> {
  await request(":commit", {
    method: "POST",
    body: JSON.stringify({ transaction, writes }),
  });
}

export async function getDocuments(paths: string[]): Promise<FirestoreDocument[]> {
  if (!paths.length) return [];
  if (paths.length > 1000 || paths.some((path) => !path || path.startsWith("/") || path.split("/").some((part) => part === ".."))) {
    throw new Error("firestore_batch_get_invalid_paths");
  }
  const documents = paths.map((path) => `${RESOURCE_ROOT}/${path}`);
  const rows = await request(":batchGet", {
    method: "POST",
    body: JSON.stringify({ documents }),
  });
  if (!Array.isArray(rows)) throw new Error("firestore_batch_get_invalid_response");
  return rows.map((row) => row?.found).filter((doc): doc is FirestoreDocument => Boolean(doc));
}

export async function listDocuments(collection: string, limit = 100): Promise<FirestoreDocument[]> {
  const data = await request(`${collection}?pageSize=${limit}`);
  return (data?.documents || []) as FirestoreDocument[];
}

export async function commitWrites(writes: Json[]): Promise<void> {
  await request(":commit", {
    method: "POST",
    body: JSON.stringify({ writes }),
  });
}

export function deleteWrite(collection: string, id: string, updateTime: string): Json {
  return {
    delete: firestoreDocumentName(collection, id),
    currentDocument: { updateTime },
  };
}


export async function queryDocumentsWithCursor(
  collection: string,
  filters: Array<{ field: string; value: unknown; op?: string }>,
  limit: number,
  orderBy: Array<{ field: string; direction?: "ASCENDING" | "DESCENDING" }>,
  startAfterValues?: Array<Record<string, unknown>>,
): Promise<FirestoreDocument[]> {
  const where = filters.length === 0 ? null : filters.length === 1
    ? { fieldFilter: { field: { fieldPath: filters[0].field }, op: filters[0].op || "EQUAL", value: toFirestore(filters[0].value) } }
    : {
      compositeFilter: {
        op: "AND",
        filters: filters.map((filter) => ({
          fieldFilter: { field: { fieldPath: filter.field }, op: filter.op || "EQUAL", value: toFirestore(filter.value) },
        })),
      },
    };
  const structuredQuery: Record<string, unknown> = {
    from: [{ collectionId: collection }],
    limit,
    orderBy: orderBy.map((item) => ({
      field: { fieldPath: item.field }, direction: item.direction || "ASCENDING",
    })),
  };
  if (where) structuredQuery.where = where;
  if (startAfterValues?.length) structuredQuery.startAt = { values: startAfterValues, before: false };
  const rows = await request(":runQuery", { method: "POST", body: JSON.stringify({ structuredQuery }) });
  return (Array.isArray(rows) ? rows : [])
    .map((row) => row.document)
    .filter((doc): doc is FirestoreDocument => Boolean(doc));
}

export function updateWriteWithDelete(
  collection: string,
  id: string,
  data: Json,
  updateTime: string,
  deleteFields: string[],
): Json {
  const fields = Object.fromEntries(Object.entries(data).map(([key, value]) => [key, toFirestore(value)]));
  return {
    update: { name: firestoreDocumentName(collection, id), fields },
    updateMask: { fieldPaths: [...new Set([...Object.keys(data), ...deleteFields])] },
    currentDocument: { updateTime },
  };
}
