import { writeAdminAudit, listAdminAuditLogs } from "../_shared/admin_audit.ts";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { ADMIN_ROLE_VALUES, buildNextCustomClaims, sameClaims, mapAdminProduct } from "./core.ts";
import {
  commitWrites, createWrite, decodeDocument, documentId, getDocument,
  queryDocuments, queryDocumentsWithCursor, updateWrite, updateWriteWithDelete,
} from "../_shared/firestore_rest.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const DB_ROOT = `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const AUTH_ROOT = `https://identitytoolkit.googleapis.com/v1/projects/${PROJECT_ID}`;
const corsHeaders = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
};
type Json = Record<string, unknown>;
type Actor = { uid: string; role: string };

function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: corsHeaders });
}
function cleanText(value: unknown, max: number): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}
function pemBytes(pem: string): Uint8Array {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const binary = atob(body);
  return Uint8Array.from(binary, (c) => c.charCodeAt(0));
}
function b64url(value: Uint8Array | string): string {
  const bytes = typeof value === "string" ? new TextEncoder().encode(value) : value;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}
let cachedAccessToken: { value: string; expiresAt: number } | null = null;
async function googleAccessToken(): Promise<string> {
  if (cachedAccessToken && cachedAccessToken.expiresAt > Date.now() + 60_000) return cachedAccessToken.value;
  // Prefer the dedicated Auth credential, but reuse the existing Firebase service account secret when it is not set.
  const raw = Deno.env.get("FIREBASE_AUTH_ADMIN_SERVICE_ACCOUNT_JSON") ||
    Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "";
  if (!raw) throw new Error("firebase_service_account_not_configured");
  let account: { client_email?: string; private_key?: string; project_id?: string };
  try {
    account = JSON.parse(raw);
  } catch {
    throw new Error("firebase_service_account_json_invalid");
  }
  if (!account.client_email || !account.private_key) throw new Error("invalid_service_account");
  if (account.project_id && account.project_id !== PROJECT_ID) {
    throw new Error("firebase_service_account_project_mismatch");
  }
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const body = b64url(JSON.stringify({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/cloud-platform",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = `${head}.${body}`;
  const keyData = new Uint8Array(pemBytes(account.private_key)).buffer as ArrayBuffer;
  const key = await crypto.subtle.importKey(
    "pkcs8", keyData, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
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
  if (!response.ok) {
    const failure = await response.json().catch(() => ({}));
    const providerCode = cleanText((failure as Json).error, 64).replace(/[^a-zA-Z0-9_-]/g, "");
    throw new Error(`google_oauth_${response.status}_${providerCode || "rejected"}`);
  }
  const token = await response.json();
  if (typeof token.access_token !== "string" || !token.access_token || !Number.isFinite(Number(token.expires_in))) {
    throw new Error("google_oauth_response_invalid");
  }
  cachedAccessToken = { value: token.access_token, expiresAt: Date.now() + Number(token.expires_in) * 1000 };
  return token.access_token;
}

type AuthUser = { localId: string; customAttributes?: string; disabled?: boolean };
async function lookupAuthUser(uid: string): Promise<AuthUser | null> {
  const response = await fetch(`${AUTH_ROOT}/accounts:lookup`, {
    method: "POST",
    headers: { authorization: `Bearer ${await googleAccessToken()}`, "content-type": "application/json" },
    body: JSON.stringify({ localId: [uid] }),
  });
  const payload = await response.json().catch(() => ({}));
  if (response.status === 404) return null;
  if (!response.ok) throw new Error("firebase_auth_lookup_failed");
  const user = Array.isArray(payload.users) ? payload.users[0] : null;
  return user && user.localId === uid ? user as AuthUser : null;
}
function parseCustomClaims(raw: unknown): Json {
  if (typeof raw !== "string" || !raw.trim()) return {};
  try {
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed as Json : {};
  } catch {
    throw new Error("firebase_custom_claims_invalid");
  }
}
async function setCustomClaims(uid: string, claims: Json): Promise<void> {
  const serialized = JSON.stringify(claims);
  if (new TextEncoder().encode(serialized).length > 1000) throw new Error("custom_claims_too_large");
  const response = await fetch(`${AUTH_ROOT}/accounts:update`, {
    method: "POST",
    headers: { authorization: `Bearer ${await googleAccessToken()}`, "content-type": "application/json" },
    body: JSON.stringify({ localId: uid, customAttributes: serialized }),
  });
  if (!response.ok) throw new Error("firebase_auth_claim_update_failed");
}
async function requireActor(token: string, allowedRoles: string[]): Promise<Actor | null> {
  const claims = await verifyFirebaseIdToken(token, { projectId: PROJECT_ID });
  if (!claims) return null;
  const role = cleanText(claims.adminRole, 40);
  if (!allowedRoles.includes(role)) return null;
  if (role === "super_admin" &&
      (claims.firebase as Json | undefined)?.sign_in_second_factor !== "totp") return null;
  const current = await lookupAuthUser(claims.sub);
  if (!current || current.disabled) return null;
  const currentClaims = parseCustomClaims(current.customAttributes);
  if (currentClaims.adminRole !== role) return null;
  return { uid: claims.sub, role };
}
function mapUser(doc: { name: string; fields?: Record<string, unknown> }): Json {
  const data = decodeDocument(doc as never) as Json;
  const uid = documentId(doc as never);
  return {
    uid,
    name: cleanText(data.nama || data.name || data.displayName || "Pengguna", 120),
    email: cleanText(data.email, 160),
    phone: cleanText(data.phone || data.telepon, 40),
    role: data.role === "courier" ? "courier" : "user",
    isActive: data.isActive !== false,
    serviceAreaIds: Array.isArray(data.serviceAreaIds) ? data.serviceAreaIds : [],
  };
}
async function courierCandidates(): Promise<Json> {
  const [users, couriers, areas] = await Promise.all([
    queryDocuments("users", [{ field: "role", value: "user" }], 50),
    queryDocuments("users", [{ field: "role", value: "courier" }], 50),
    queryDocuments("belanjaku_delivery_areas", [], 100),
  ]);
  return {
    users: users.map(mapUser),
    couriers: couriers.map(mapUser),
    areas: areas.filter((doc) => decodeDocument(doc).isActive !== false).map((doc) => {
      const data = decodeDocument(doc);
      const id = documentId(doc);
      return { id, name: cleanText(data.name || data.nama || data.title || id, 120) };
    }),
  };
}
async function listAuditLogs(input: Json): Promise<Json> {
  const cursor = input.cursor && typeof input.cursor === "object"
    ? input.cursor as Json : {};
  const cursorCreatedAtMs = Number(cursor.createdAtMs);
  const cursorId = cleanText(cursor.id, 36);
  return await listAdminAuditLogs({
    cursorCreatedAtMs: Number.isFinite(cursorCreatedAtMs) ? cursorCreatedAtMs : null,
    cursorId: /^[0-9a-f-]{36}$/i.test(cursorId) ? cursorId : null,
    limit: 25,
  });
}
async function setRole(actor: Actor, input: Json): Promise<Json> {
  const uid = cleanText(input.uid, 128);
  const role = cleanText(input.role, 40);
  if (!uid || uid.includes("/") || uid === actor.uid || !ADMIN_ROLE_VALUES.has(role)) {
    throw new Error("invalid_role_target");
  }
  const [target, profile] = await Promise.all([
    lookupAuthUser(uid),
    getDocument(`users/${encodeURIComponent(uid)}`),
  ]);
  if (!target || target.disabled) throw new Error("auth_user_not_found");
  if (!profile) throw new Error("user_profile_not_found");
  const previousClaims = parseCustomClaims(target.customAttributes);
  const previousRole = cleanText(previousClaims.adminRole, 40) || "user";
  const nextClaims = buildNextCustomClaims(previousClaims, role);
  let claimsChanged = false;
  try {
    await setCustomClaims(uid, nextClaims);
    claimsChanged = true;
    await commitWrites([updateWriteWithDelete("users", encodeURIComponent(uid), {
      role: role === "user" ? "user" : (role === "super_admin" ? "admin" : role),
      updatedAt: new Date().toISOString(),
    }, profile.updateTime || "", role === "user" ? ["adminRole"] : [])]);
    await writeAdminAudit({ actorUid: actor.uid, actorRole: actor.role, action: "ADMIN_ROLE_CHANGE", resourceType: "users", resourceId: uid, targetUid: uid, outcome: "SUCCESS", metadata: { previousRole, nextRole: role } }).catch(() => undefined);
    return { success: true, uid, role };
  } catch {
    let rollbackRequired = claimsChanged;
    let manualReviewRequired = false;
    if (!claimsChanged) {
      // A network failure can occur after Identity Platform accepted the
      // claims update. Re-read before deciding whether rollback is necessary.
      try {
        const latest = await lookupAuthUser(uid);
        if (!latest) {
          manualReviewRequired = true;
        } else {
          const latestClaims = parseCustomClaims(latest.customAttributes);
          if (sameClaims(latestClaims, nextClaims)) rollbackRequired = true;
          else if (!sameClaims(latestClaims, previousClaims)) manualReviewRequired = true;
        }
      } catch {
        manualReviewRequired = true;
      }
    }
    if (rollbackRequired) {
      try {
        await setCustomClaims(uid, previousClaims);
      } catch {
        manualReviewRequired = true;
      }
    }
    if (manualReviewRequired) {
      await writeAdminAudit({ actorUid: actor.uid, actorRole: actor.role, action: "ADMIN_ROLE_CHANGE", resourceType: "users", resourceId: uid, targetUid: uid, outcome: "MANUAL_REVIEW", metadata: { previousRole, nextRole: role, errorCode: "CLAIMS_STATE_UNCERTAIN_OR_ROLLBACK_FAILED" } }).catch(() => undefined);
      throw new Error("role_update_requires_manual_review");
    }
    await writeAdminAudit({ actorUid: actor.uid, actorRole: actor.role, action: "ADMIN_ROLE_CHANGE", resourceType: "users", resourceId: uid, targetUid: uid, outcome: "FAILED", metadata: { previousRole, nextRole: role, errorCode: "ROLE_UPDATE_FAILED" } }).catch(() => undefined);
    throw new Error("role_update_failed");
  }
}

async function listProducts(input: Json): Promise<Json> {
  const pageSizeRaw = input.pageSize === undefined ? 25 : Number(input.pageSize);
  if (!Number.isInteger(pageSizeRaw) || pageSizeRaw < 1 || pageSizeRaw > 50) throw new Error('invalid_page_size');
  const cursor = input.cursor == null ? null : cleanText(input.cursor, 1500);
  if (input.cursor != null && (!cursor || cursor.includes('/'))) throw new Error('invalid_product_cursor');
  const startAfterValues = cursor ? [{ referenceValue: `${DB_ROOT}/products/${encodeURIComponent(cursor)}` }] : undefined;
  const docs = await queryDocumentsWithCursor('products', [], pageSizeRaw + 1,
    [{ field: '__name__', direction: 'ASCENDING' }], startAfterValues);
  const page = docs.slice(0, pageSizeRaw);
  return { items: page.map((doc) => mapAdminProduct(documentId(doc), decodeDocument(doc))),
    nextCursor: docs.length > pageSizeRaw && page.length ? documentId(page[page.length - 1]) : null };
}
async function setCourierRole(actor: Actor, input: Json): Promise<Json> {
  const uid = cleanText(input.uid, 128);
  const makeCourier = input.makeCourier === true;
  const areaIds = Array.isArray(input.serviceAreaIds)
    ? [...new Set(input.serviceAreaIds.filter((value): value is string => typeof value === 'string').map((value) => value.trim()).filter(Boolean))].slice(0, 50)
    : [];
  if (!uid || uid.includes('/') || uid === actor.uid) throw new Error('invalid_courier_target');
  if (makeCourier && !areaIds.length) throw new Error('courier_service_area_required');
  const profile = await getDocument('users/' + encodeURIComponent(uid));
  if (!profile) throw new Error('user_profile_not_found');
  const current = decodeDocument(profile) as Json;
  if (current.role === 'admin') throw new Error('admin_role_cannot_be_changed');
  const now = new Date().toISOString();
  const fields: Json = makeCourier ? {
    role: 'courier', serviceAreaIds: areaIds, courierApproved: true,
    courierApprovedBy: actor.uid, courierApprovedAt: now, isActive: true, updatedAt: now,
  } : {
    role: 'user', courierApproved: false, courierRevokedBy: actor.uid,
    courierRevokedAt: now, updatedAt: now,
  };
  const writes = [
    updateWriteWithDelete('users', encodeURIComponent(uid), fields, profile.updateTime || '', makeCourier ? [] : ['serviceAreaIds']),
  ];
  await commitWrites(writes);
  await writeAdminAudit({ actorUid: actor.uid, actorRole: actor.role, action: makeCourier ? "BELANJAKU_COURIER_ROLE_GRANTED" : "BELANJAKU_COURIER_ROLE_REVOKED", resourceType: "users", resourceId: uid, targetUid: uid, outcome: "SUCCESS", metadata: { before: { role: current.role || "user" }, after: makeCourier ? { role: "courier", serviceAreaIds: areaIds } : { role: "user" } } }).catch(() => undefined);
  return makeCourier ? { success: true, uid, role: 'courier', serviceAreaIds: areaIds } : { success: true, uid, role: 'user' };
}

async function setBelanjakuRelease(input: Json, actor: Actor): Promise<Json> {
  if (typeof input.enabled !== 'boolean') throw new Error('invalid_release_status');
  const now = new Date().toISOString();
  const setting = await getDocument('settings/belanjaku');
  const write = setting
    ? updateWrite('settings', 'belanjaku', { releaseEnabled: input.enabled, releaseUpdatedAt: now, releaseUpdatedBy: actor.uid }, setting.updateTime || '')
    : createWrite('settings', 'belanjaku', { releaseEnabled: input.enabled, releaseUpdatedAt: now, releaseUpdatedBy: actor.uid });
  await commitWrites([write]);
  await writeAdminAudit({ actorUid: actor.uid, actorRole: actor.role, action: "BELANJAKU_RELEASE_TOGGLED", resourceType: "settings", resourceId: "belanjaku", outcome: "SUCCESS", metadata: { after: { releaseEnabled: input.enabled } } }).catch(() => undefined);
  return { success: true, releaseEnabled: input.enabled };
}

function firestoreValue(value: unknown): Json {
  if (value && typeof value === "object" && ("timestampValue" in value || "integerValue" in value || "stringValue" in value || "arrayValue" in value)) return value as Json;
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "number" && Number.isInteger(value)) return { integerValue: String(value) };
  if (typeof value === "number") return { doubleValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(firestoreValue) } };
  return { nullValue: null };
}
function aggregationWhere(filters: Array<{field:string;op:string;value:unknown}>): Json | undefined {
  if (!filters.length) return undefined;
  const mapped=filters.map((f)=>({fieldFilter:{field:{fieldPath:f.field},op:f.op,value:firestoreValue(f.value)}}));
  return mapped.length===1?mapped[0]:{compositeFilter:{op:"AND",filters:mapped}};
}
async function firestoreAggregate(collection:string,filters:Array<{field:string;op:string;value:unknown}>,aggregations:Array<Json>):Promise<Json>{
  const structuredQuery:Json={from:[{collectionId:collection}]};
  const where=aggregationWhere(filters);if(where)structuredQuery.where=where;
  const token=await googleAccessToken();
  const response=await fetch(`${DB_ROOT}:runAggregationQuery`,{
    method:"POST",headers:{authorization:`Bearer ${token}`,"content-type":"application/json"},
    body:JSON.stringify({structuredAggregationQuery:{structuredQuery,aggregations}}),
  });
  if(!response.ok){
    const responseText=await response.text().catch(()=>"");
    let providerStatus="unknown";
    let providerMessage=responseText;
    try{
      const failure=JSON.parse(responseText) as Json;
      const providerError=failure.error;
      if(providerError&&typeof providerError==="object"){
        const errorObject=providerError as Json;
        providerStatus=cleanText(errorObject.status,48)||"unknown";
        providerMessage=cleanText(errorObject.message,300);
      }else if(typeof providerError==="string"){
        providerMessage=providerError;
      }
    }catch{
      // Keep the raw non-JSON response only in sanitized server logs.
    }
    providerStatus=providerStatus.replace(/[^A-Z0-9_]/g,"");
    providerMessage=providerMessage.replace(/[\r\n\t]+/g," ").replace(/[^a-zA-Z0-9 _.,:;()\[\]{}'\-]/g,"").slice(0,300);
    console.error("firestore_aggregation_rejected",{collection,httpStatus:response.status,providerStatus:providerStatus||"unknown",providerMessage:providerMessage||"empty_response"});
    throw new Error(`firestore_aggregation_${collection}_${response.status}_${providerStatus||"failed"}`);
  }
  const payload=await response.json();
  const row=Array.isArray(payload)?payload.find((item)=>item.result):payload;
  return (row?.result?.aggregateFields||{}) as Json;
}
function aggregateNumber(value:unknown):number{
  if(!value||typeof value!=="object")return 0;
  const v=value as Json;
  const n=Number(v.integerValue??v.doubleValue??0);
  return Number.isFinite(n)?n:0;
}
async function dailyKpis(input:Json,role:string):Promise<Json>{
  const startMs=Number(input.startAtMs),requestedEndMs=Number(input.endAtMs),now=Date.now();
  if(!Number.isFinite(startMs)||!Number.isFinite(requestedEndMs)||requestedEndMs<=startMs||
    requestedEndMs-startMs>26*60*60*1000||startMs>now+5*60*1000)throw new Error("invalid_kpi_range");
  // The dashboard requests the full local calendar day (midnight to next midnight).
  // Future end boundaries are valid; cap the query at the current server time.
  const endMs=Math.min(requestedEndMs,now);
  if(endMs<=startMs)throw new Error("empty_kpi_range");
  const start=new Date(startMs).toISOString(),end=new Date(endMs).toISOString();
  const result:Json={role};
  const financeAccess=role==="finance"||role==="super_admin";
  const csAccess=role==="cs"||role==="super_admin";
  const marketingAccess=role==="marketing"||role==="super_admin";
  const opsAccess=role==="ops"||role==="super_admin";
  const count=[{alias:"count",count:{}}];
  if(financeAccess){
    const [all,failed,totals,withdrawals]=await Promise.all([
      firestoreAggregate("transactions",[{field:"createdAt",op:"GREATER_THAN_OR_EQUAL",value:{timestampValue:start}},{field:"createdAt",op:"LESS_THAN",value:{timestampValue:end}}],count),
      firestoreAggregate("transactions",[{field:"createdAt",op:"GREATER_THAN_OR_EQUAL",value:{timestampValue:start}},{field:"createdAt",op:"LESS_THAN",value:{timestampValue:end}},{field:"status",op:"EQUAL",value:"FAILED"}],count),
      firestoreAggregate("transactions",[{field:"createdAt",op:"GREATER_THAN_OR_EQUAL",value:{timestampValue:start}},{field:"createdAt",op:"LESS_THAN",value:{timestampValue:end}},{field:"status",op:"EQUAL",value:"SUCCESS"}],[
        {alias:"omzet",sum:{field:{fieldPath:"amount"}}},
        {alias:"margin",sum:{field:{fieldPath:"margin"}}},
        {alias:"fee",sum:{field:{fieldPath:"fee"}}},
      ]),
      firestoreAggregate("withdrawal_requests",[{field:"status",op:"EQUAL",value:"PENDING"}],count),
    ]);
    const omzet=aggregateNumber(totals.omzet),margin=aggregateNumber(totals.margin),fee=aggregateNumber(totals.fee);
    result.transactionCount=aggregateNumber(all.count);
    result.failedCount=aggregateNumber(failed.count);
    result.omzet=omzet;
    result.marginNet=Number.isFinite(margin-fee)?margin-fee:0;
    result.withdrawalsPending=aggregateNumber(withdrawals.count);
  }
  if(csAccess){
    const [complaints,kyc]=await Promise.all([
      firestoreAggregate("keluhan_pelanggan",[{field:"status",op:"EQUAL",value:"Pending"}],count),
      firestoreAggregate("users",[{field:"kycStatus",op:"EQUAL",value:"Pending"}],count),
    ]);
    result.complaintsNew=aggregateNumber(complaints.count);
    result.kycPending=aggregateNumber(kyc.count);
  }
  if(marketingAccess){
    const [promos,banners]=await Promise.all([
      firestoreAggregate("promos",[],count),
      firestoreAggregate("banners",[],count),
    ]);
    result.promosTotal=aggregateNumber(promos.count);
    result.bannersTotal=aggregateNumber(banners.count);
  }
  if(opsAccess){
    const orders=await firestoreAggregate("belanjaku_orders",[{field:"status",op:"IN",value:["CONFIRMED","ASSIGNED","PREPARING"]}],count);
    result.belanjakuOrdersPending=aggregateNumber(orders.count);
  }
  return result;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const authorization = request.headers.get("authorization") || "";
  const bearer = authorization.toLowerCase().startsWith("bearer ")
    ? authorization.slice(7).trim() : authorization.trim();
  let input: Json;
  try {
    input = await request.json();
  } catch {
    return json({ error: "invalid_json" }, 400);
  }
  const action = cleanText(input.action, 40);
  if (!action) return json({ error: "invalid_action" }, 400);
  try {
    const allowed = action === "courier_candidates" || action === "set_courier_role" || action === "set_belanjaku_release" ? ["ops", "super_admin"] :
      action === "audit_logs" || action === "set_role" ? ["super_admin"] :
      action === "list_products" ? ["finance", "super_admin"] :
      action === "daily_kpis" ? ["super_admin", "finance", "cs", "marketing", "ops"] : [];
    if (!allowed.length) return json({ error: "unknown_action" }, 400);
    const actor = await requireActor(bearer, allowed);
    if (!actor) return json({ error: "forbidden" }, 403);
    await writeAdminAudit({ actorUid: actor.uid, actorRole: actor.role, action, resourceType: "admin_operations", metadata: input, request });
    if (action === "courier_candidates") return json(await courierCandidates());
    if (action === "audit_logs") return json(await listAuditLogs(input));
    if (action === "set_role") return json(await setRole(actor, input));
    if (action === "list_products") return json(await listProducts(input));
    if (action === "set_courier_role") return json(await setCourierRole(actor, input));
    if (action === "set_belanjaku_release") return json(await setBelanjakuRelease(input, actor));
    if (action === "daily_kpis") return json(await dailyKpis(input, actor.role));
    return json({ error: "unknown_action" }, 400);
  } catch (error) {
    // Keep upstream diagnostics in server logs only; never return provider messages or credentials to the browser.
    const errorCode = error instanceof Error
      ? error.message.replace(/[^a-zA-Z0-9_.:-]/g, "_").slice(0, 180)
      : "unknown_error";
    console.error("admin_operations_request_failed", { action, errorCode });
    return json({ error: "admin_operation_failed" }, 503);
  }
});
