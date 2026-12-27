import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import {
  beginTransaction,
  commitTransaction,
  commitWrites,
  createWrite,
  decodeDocument,
  deleteWrite,
  documentId,
  getDocument,
  queryDocuments,
  rollbackTransaction,
  updateWrite,
} from "../_shared/firestore_rest.ts";
import { validateVoucher } from "./voucher_engine.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type Claims = Record<string, unknown> & { sub: string; email_verified?: boolean; adminRole?: string; firebase?: Record<string, unknown> };
type Json = Record<string, any>;

function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: { ...corsHeaders, "cache-control": "no-store" } });
}
function safeText(value: unknown, max = 120): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}
function sha256(value: string): Promise<string> {
  return crypto.subtle.digest("SHA-256", new TextEncoder().encode(value))
    .then((bytes) => Array.from(new Uint8Array(bytes), (byte) => byte.toString(16).padStart(2, "0")).join(""));
}
function normalizeCode(value: unknown): string {
  const code = safeText(value, 24).toUpperCase();
  if (!/^[A-Z0-9-]{3,24}$/.test(code)) throw new Error("invalid_voucher_code");
  return code;
}
function marketingAllowed(claims: Claims): boolean {
  if (claims.adminRole !== "marketing" && claims.adminRole !== "super_admin") return false;
  return claims.firebase?.sign_in_second_factor === "totp";
}
function toPublicVoucher(code: string, data: Json): Json {
  return {
    code,
    title: safeText(data.title),
    description: safeText(data.description, 500),
    discountType: data.discountType || "",
    value: Number.isSafeInteger(data.value) ? data.value : 0,
    maxDiscount: Number.isSafeInteger(data.maxDiscount) ? data.maxDiscount : null,
    minSubtotal: Number.isSafeInteger(data.minSubtotal) ? data.minSubtotal : 0,
    budget: Number.isSafeInteger(data.budget) ? data.budget : 0,
    startsAtMs: Number.isSafeInteger(data.startsAtMs) ? data.startsAtMs : 0,
    endsAtMs: Number.isSafeInteger(data.endsAtMs) ? data.endsAtMs : 0,
    status: data.status || "DRAFT",
    isActive: data.isActive === true,
    totalQuota: data.totalQuota || 0,
    perUserQuota: data.perUserQuota || 1,
    claimedCount: data.claimedCount || 0,
    usedCount: data.usedCount || 0,
    reservedCount: data.reservedCount || 0,
    reservedBudget: Number.isSafeInteger(data.reservedBudget) ? data.reservedBudget : 0,
    skus: Array.isArray(data.skus) ? data.skus : [],
    categories: Array.isArray(data.categories) ? data.categories : [],
    brands: Array.isArray(data.brands) ? data.brands : [],
    memberLevels: Array.isArray(data.memberLevels) ? data.memberLevels : [],
    requireKyc: data.requireKyc === true,
    kycRequirement: data.kycRequirement || (data.requireKyc === true ? "VERIFIED" : "ANY"),
    newUsersOnly: data.newUsersOnly === true,
    daysOfWeek: Array.isArray(data.daysOfWeek) ? data.daysOfWeek : [],
    startMinute: data.startMinute ?? null,
    endMinute: data.endMinute ?? null,
    cashbackCap: data.cashbackCap ?? null,
    discountIssued: Number.isSafeInteger(data.discountIssued) ? data.discountIssued : 0,
    cashbackIssued: Number.isSafeInteger(data.cashbackIssued) ? data.cashbackIssued : 0,
  };
}
function jakartaDayKey(date = new Date()): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Jakarta", year: "numeric", month: "2-digit", day: "2-digit",
  }).formatToParts(date);
  const values = Object.fromEntries(parts.map((part) => [part.type, part.value]));
  return `${values.year}-${values.month}-${values.day}`;
}
function firestoreTimestamp(): string { return new Date().toISOString(); }

async function incrementClaimAttempts(uid: string, deviceKey: string, dayKey: string): Promise<void> {
  const limitId = await sha256(uid + "\n" + dayKey);
  const deviceLimitId = await sha256(deviceKey + "\n" + dayKey);
  const transaction = await beginTransaction();
  try {
    const [limitDoc, deviceDoc] = await Promise.all([
      getDocument(`voucher_claim_limits/${limitId}`, transaction),
      getDocument(`voucher_device_claim_limits/${deviceLimitId}`, transaction),
    ]);
    const limit = limitDoc ? decodeDocument(limitDoc) : {};
    const deviceLimit = deviceDoc ? decodeDocument(deviceDoc) : {};
    const attempts = Number.isSafeInteger(limit.attempts) ? limit.attempts : 0;
    const deviceAttempts = Number.isSafeInteger(deviceLimit.attempts) ? deviceLimit.attempts : 0;
    if (attempts >= 30) throw new Error("account_daily_limit");
    if (deviceAttempts >= 20) throw new Error("device_daily_limit");
    const now = firestoreTimestamp();
    const writes = [
      limitDoc
        ? updateWrite("voucher_claim_limits", limitId, { uid, dayKey, attempts: attempts + 1, updatedAt: now }, limitDoc.updateTime!)
        : createWrite("voucher_claim_limits", limitId, { uid, dayKey, attempts: 1, updatedAt: now }),
      deviceDoc
        ? updateWrite("voucher_device_claim_limits", deviceLimitId, { deviceHash: deviceLimitId, dayKey, attempts: deviceAttempts + 1, updatedAt: now }, deviceDoc.updateTime!)
        : createWrite("voucher_device_claim_limits", deviceLimitId, { deviceHash: deviceLimitId, dayKey, attempts: 1, updatedAt: now }),
    ];
    await commitTransaction(transaction, writes);
  } catch (error) {
    await rollbackTransaction(transaction).catch(() => undefined);
    throw error;
  }
}

async function claimVoucher(uid: string, input: Json): Promise<Json> {
  const code = normalizeCode(input.code);
  const deviceKey = safeText(input.deviceKey, 64).toLowerCase();
  if (!/^[a-f0-9]{64}$/.test(deviceKey)) throw new Error("invalid_device_key");
  await incrementClaimAttempts(uid, deviceKey, jakartaDayKey());

  const transaction = await beginTransaction();
  try {
    const [voucherDoc, userDoc, claimDocs] = await Promise.all([
      getDocument(`vouchers/${code}`, transaction),
      getDocument(`users/${uid}`, transaction),
      queryDocuments("voucher_claims", [
        { field: "uid", value: uid },
        { field: "voucherCode", value: code },
      ], 500, transaction),
    ]);
    if (!voucherDoc || !userDoc) throw new Error("voucher_or_user_not_found");
    const voucher = decodeDocument(voucherDoc);
    const user = decodeDocument(userDoc);
    const claims = claimDocs.map((doc) => ({ id: documentId(doc), data: decodeDocument(doc), doc }));
    const reusable = claims.find(({ data }) => ["CLAIMED", "RESERVED"].includes(String(data.status || "")));
    if (reusable) {
      await rollbackTransaction(transaction);
      return { success: true, reused: true, claimId: reusable.id, status: reusable.data.status };
    }
    if (claims.length >= 500) throw new Error("claim_history_limit_reached");
    const consumed = claims.filter(({ data }) => ["CLAIMED", "RESERVED", "REDEEMED"].includes(String(data.status || ""))).length;
    const nowMs = Date.now();
    const startsAt = Number.isSafeInteger(voucher.startsAtMs) ? voucher.startsAtMs : 0;
    const endsAt = Number.isSafeInteger(voucher.endsAtMs) ? voucher.endsAtMs : 0;
    const usedCount = Number.isSafeInteger(voucher.usedCount) ? voucher.usedCount : 0;
    const totalQuota = Number.isSafeInteger(voucher.totalQuota) ? voucher.totalQuota : 0;
    const perUserQuota = Number.isSafeInteger(voucher.perUserQuota) ? voucher.perUserQuota : 1;
    if (consumed >= perUserQuota) throw new Error("user_quota_exhausted");
    if (voucher.isActive !== true || voucher.status !== "ACTIVE" ||
        (startsAt && nowMs < startsAt) || (endsAt && nowMs >= endsAt) ||
        totalQuota < 1 || usedCount >= totalQuota) throw new Error("voucher_inactive_or_exhausted");
    if (user.role !== "user" || user.disabled === true || user.isBlocked === true) {
      throw new Error("account_not_eligible");
    }
    if (!voucherDoc.updateTime || !userDoc.updateTime) throw new Error("firestore_update_time_missing");
    const claimId = await sha256(code + "\n" + uid + "\n" + claims.length);
    const now = firestoreTimestamp();
    await commitTransaction(transaction, [
      updateWrite("vouchers", code, { claimedCount: (Number.isSafeInteger(voucher.claimedCount) ? voucher.claimedCount : 0) + 1, updatedAt: now }, voucherDoc.updateTime),
      createWrite("voucher_claims", claimId, {
        claimId, voucherCode: code, uid, status: "CLAIMED", claimedAt: now, updatedAt: now,
      }),
    ]);
    return { success: true, claimId, status: "CLAIMED" };
  } catch (error) {
    await rollbackTransaction(transaction).catch(() => undefined);
    throw error;
  }
}


function safeInteger(value: unknown, fallback = 0): number {
  const number = Number(value);
  return Number.isSafeInteger(number) ? number : fallback;
}
function randomVoucherSuffix(): string {
  const bytes = new Uint8Array(4);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("").toUpperCase();
}
async function adminUpsertVoucher(actorUid: string, actorRole: string, input: Json): Promise<Json> {
  if (!input.voucher || typeof input.voucher !== "object" || Array.isArray(input.voucher)) {
    throw new Error("invalid_voucher_payload");
  }
  let voucher: Json;
  try { voucher = validateVoucher(input.voucher); }
  catch (error) { throw new Error(`invalid_voucher:${error instanceof Error ? error.message : "validation_failed"}`); }
  const title = safeText(voucher.title, 120);
  if (!title) throw new Error("voucher_title_required");
  const allowedStatuses = ["DRAFT", "SCHEDULED", "ACTIVE", "PAUSED", "COMPLETED", "ARCHIVED"];
  const status = allowedStatuses.includes(String(voucher.status).toUpperCase())
    ? String(voucher.status).toUpperCase() : "DRAFT";
  const transaction = await beginTransaction();
  try {
    const existing = await getDocument(`vouchers/${voucher.code}`, transaction);
    const previous = existing ? decodeDocument(existing) : {};
    const claimedCount = safeInteger(previous.claimedCount);
    const usedCount = safeInteger(previous.usedCount);
    const reservedCount = safeInteger(previous.reservedCount);
    const reservedBudget = safeInteger(previous.reservedBudget);
    const promoCost = safeInteger(previous.discountIssued) + safeInteger(previous.cashbackIssued);
    if (voucher.budget > 0 && voucher.budget < promoCost + reservedBudget) {
      throw new Error("voucher_budget_below_spent_or_reserved");
    }
    if (voucher.totalQuota < usedCount + reservedCount) {
      throw new Error("voucher_quota_below_used_or_reserved");
    }
    const effectiveStatus = usedCount >= voucher.totalQuota ? "EXHAUSTED" : status;
    const now = firestoreTimestamp();
    const payload = {
      ...voucher,
      title,
      description: safeText(voucher.description, 500),
      status: effectiveStatus,
      isActive: effectiveStatus === "ACTIVE",
      claimedCount,
      usedCount,
      reservedCount,
      reservedBudget,
      redeemedCount: safeInteger(previous.redeemedCount),
      createdAt: previous.createdAt || now,
      createdBy: previous.createdBy || actorUid,
      updatedAt: now,
      updatedBy: actorUid,
    };
    const auditId = crypto.randomUUID();
    const audit = {
      action: existing ? "VOUCHER_UPDATED" : "VOUCHER_CREATED",
      actorUid,
      actorRole,
      resourceId: voucher.code,
      before: existing ? { status: previous.status || null, totalQuota: previous.totalQuota || 0 } : null,
      after: { status, totalQuota: voucher.totalQuota, discountType: voucher.discountType },
      createdAt: now,
    };
    const writes = [
      existing
        ? updateWrite("vouchers", voucher.code, payload, existing.updateTime!)
        : createWrite("vouchers", voucher.code, payload),
      createWrite("audit_logs", auditId, audit),
    ];
    await commitTransaction(transaction, writes);
    return { success: true, code: voucher.code, status: effectiveStatus };
  } catch (error) {
    await rollbackTransaction(transaction).catch(() => undefined);
    throw error;
  }
}
async function adminGenerateVoucherCodes(actorUid: string, actorRole: string, input: Json): Promise<Json> {
  const template = input.template;
  const prefix = safeText(input.prefix, 10).toUpperCase();
  const count = Number(input.count);
  if (!/^[A-Z0-9]{2,10}$/.test(prefix) || !Number.isSafeInteger(count) || count < 1 || count > 200 ||
      !template || typeof template !== "object" || Array.isArray(template)) throw new Error("invalid_voucher_generation_input");
  const title = safeText(template.title, 120);
  if (!title) throw new Error("voucher_title_required");
  const statusValue = String(template.status || "DRAFT").toUpperCase();
  const status = ["DRAFT", "SCHEDULED", "ACTIVE"].includes(statusValue) ? statusValue : "DRAFT";
  const codes: string[] = [];
  const docs: Array<{ code: string; normalized: Json }> = [];
  const seen = new Set<string>();
  let attempts = 0;
  while (codes.length < count && attempts < count * 20) {
    attempts++;
    const code = prefix + randomVoucherSuffix();
    if (code.length > 24 || seen.has(code)) continue;
    if (await getDocument(`vouchers/${code}`)) continue;
    let normalized: Json;
    try { normalized = validateVoucher({ ...template, code, title, status }); }
    catch (error) { throw new Error(`invalid_voucher_template:${error instanceof Error ? error.message : "validation_failed"}`); }
    seen.add(code);
    codes.push(code);
    docs.push({ code, normalized });
  }
  if (codes.length !== count) throw new Error("voucher_code_generation_aborted");
  const now = firestoreTimestamp();
  const writes = docs.map(({ code, normalized }) => createWrite("vouchers", code, {
    ...normalized,
    title,
    description: safeText(template.description, 500),
    status,
    isActive: status === "ACTIVE",
    claimedCount: 0,
    usedCount: 0,
    reservedCount: 0,
    reservedBudget: 0,
    redeemedCount: 0,
    cashbackIssued: 0,
    discountIssued: 0,
    createdBy: actorUid,
    updatedBy: actorUid,
    createdAt: now,
    updatedAt: now,
  }));
  writes.push(createWrite("audit_logs", crypto.randomUUID(), {
    action: "VOUCHER_CODES_GENERATED", actorUid, actorRole,
    resourceId: prefix, after: { prefix, count: codes.length, status }, createdAt: now,
  }));
  await commitWrites(writes);
  return { success: true, prefix, count: codes.length, codes };
}
async function adminListVouchers(): Promise<Json> {
  const docs = await queryDocuments("vouchers", [], 500, undefined, { field: "updatedAt", direction: "DESCENDING" });
  return { items: docs.map((doc) => toPublicVoucher(documentId(doc), decodeDocument(doc))) };
}
async function adminGetVoucherReport(): Promise<Json> {
  const docs = await queryDocuments("vouchers", [], 500);
  const report = docs.reduce((sum: Json, doc) => {
    const data = decodeDocument(doc);
    sum.vouchers++;
    sum.claimed += safeInteger(data.claimedCount);
    sum.redeemed += safeInteger(data.redeemedCount);
    sum.cashbackIssued += safeInteger(data.cashbackIssued);
    sum.discountIssued += safeInteger(data.discountIssued);
    const budget = safeInteger(data.budget);
    const reserved = safeInteger(data.reservedBudget);
    const spent = safeInteger(data.discountIssued) + safeInteger(data.cashbackIssued);
    if (budget > 0) {
      sum.budget += budget;
      sum.budgetRemaining += Math.max(0, budget - spent - reserved);
      sum.budgetOverrun += Math.max(0, spent + reserved - budget);
    } else sum.unlimitedBudgetVouchers++;
    sum.reservedBudget += reserved;
    return sum;
  }, { vouchers: 0, claimed: 0, redeemed: 0, cashbackIssued: 0, discountIssued: 0,
    budget: 0, budgetRemaining: 0, budgetOverrun: 0, unlimitedBudgetVouchers: 0, reservedBudget: 0 });
  report.totalPromoCost = report.cashbackIssued + report.discountIssued;
  report.budgetReserved = report.reservedBudget;
  return report;
}


async function refreshVoucherLifecycle(): Promise<Json> {
  const now = Date.now();
  const docs = await queryDocuments("vouchers", [], 500);
  const writes: Json[] = [];
  const completedCodes: string[] = [];
  for (const doc of docs) {
    const voucher = decodeDocument(doc);
    const status = String(voucher.status || "DRAFT").toUpperCase();
    const startsAt = Number.isSafeInteger(voucher.startsAtMs) ? voucher.startsAtMs : 0;
    const endsAt = Number.isSafeInteger(voucher.endsAtMs) ? voucher.endsAtMs : 0;
    const used = Number.isSafeInteger(voucher.usedCount) ? voucher.usedCount : 0;
    const quota = Number.isSafeInteger(voucher.totalQuota) ? voucher.totalQuota : 0;
    let nextStatus = status;
    if (["ACTIVE", "SCHEDULED"].includes(status) && endsAt && now >= endsAt) {
      nextStatus = "COMPLETED";
    } else if (["ACTIVE", "SCHEDULED", "EXHAUSTED"].includes(status) && quota > 0 && used >= quota) {
      nextStatus = "EXHAUSTED";
    } else if (status === "EXHAUSTED" && quota > used && (!endsAt || now < endsAt)) {
      nextStatus = "ACTIVE";
    } else if (status === "SCHEDULED" && (!startsAt || now >= startsAt)) {
      nextStatus = "ACTIVE";
    }
    if (nextStatus === "COMPLETED" && status !== "COMPLETED") completedCodes.push(documentId(doc));
    if (nextStatus !== status || (voucher.isActive === true) !== (nextStatus === "ACTIVE")) {
      if (!doc.updateTime) throw new Error("firestore_update_time_missing");
      writes.push(updateWrite("vouchers", documentId(doc), {
        status: nextStatus, isActive: nextStatus === "ACTIVE", lifecycleUpdatedAt: firestoreTimestamp(),
      }, doc.updateTime));
    }
  }
  if (writes.length) await commitWrites(writes);

  let expiredClaims = 0;
  for (const voucherCode of completedCodes) {
    while (true) {
      const claims = await queryDocuments("voucher_claims", [
        { field: "voucherCode", value: voucherCode },
        { field: "status", value: "CLAIMED" },
      ], 400);
      if (!claims.length) break;
      const nowIso = firestoreTimestamp();
      const claimWrites = claims.filter((doc) => Boolean(doc.updateTime)).map((doc) =>
        updateWrite("voucher_claims", documentId(doc), {
          status: "EXPIRED", expiredAt: nowIso, updatedAt: nowIso,
        }, doc.updateTime!));
      if (!claimWrites.length) break;
      await commitWrites(claimWrites);
      expiredClaims += claimWrites.length;
      if (claims.length < 400) break;
    }
  }

  const cutoff = jakartaDayKey(new Date(now - 35 * 24 * 60 * 60 * 1000));
  let cleanedLimits = 0;
  for (const collection of ["voucher_claim_limits", "voucher_device_claim_limits"]) {
    const expired = await queryDocuments(collection, [{ field: "dayKey", op: "LESS_THAN", value: cutoff }], 400);
    const deletes = expired.filter((doc) => Boolean(doc.updateTime)).map((doc) =>
      deleteWrite(collection, documentId(doc), doc.updateTime!));
    if (deletes.length) {
      await commitWrites(deletes);
      cleanedLimits += deletes.length;
    }
  }
  return { success: true, vouchersChecked: docs.length, voucherUpdates: writes.length, expiredClaims, cleanedLimits };
}

async function listMyVouchers(uid: string): Promise<Json> {
  const claims = await queryDocuments("voucher_claims", [{ field: "uid", value: uid }], 100, undefined, { field: "claimedAt", direction: "DESCENDING" });
  const items: Json[] = [];
  for (const claimDoc of claims) {
    const claim = decodeDocument(claimDoc);
    const code = safeText(claim.voucherCode, 24);
    if (!code) continue;
    const voucherDoc = await getDocument(`vouchers/${encodeURIComponent(code)}`);
    if (!voucherDoc) continue;
    const claimedAt = typeof claim.claimedAt === "string" ? Date.parse(claim.claimedAt) : NaN;
    items.push({
      claimId: documentId(claimDoc),
      status: claim.status || "CLAIMED",
      claimedAtMs: Number.isFinite(claimedAt) ? claimedAt : null,
      voucher: toPublicVoucher(code, decodeDocument(voucherDoc)),
    });
  }
  items.sort((a, b) => Number(b.claimedAtMs || 0) - Number(a.claimedAtMs || 0));
  return { items };
}

async function matchesLifecycleSecret(request: Request): Promise<boolean> {
  const expected = Deno.env.get("VOUCHER_LIFECYCLE_SECRET") || "";
  const supplied = (request.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
  if (!expected || !supplied || supplied.length > 512) return false;
  const [left, right] = await Promise.all([
    crypto.subtle.digest("SHA-256", new TextEncoder().encode(expected)),
    crypto.subtle.digest("SHA-256", new TextEncoder().encode(supplied)),
  ]);
  const a = new Uint8Array(left);
  const b = new Uint8Array(right);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

async function callVoucherRpc(name: string, args: Json): Promise<Json> {
  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  if (!supabaseUrl || !serviceKey) throw new Error("voucher_db_not_configured");
  const response = await fetch(`${supabaseUrl}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      apikey: serviceKey,
      authorization: `Bearer ${serviceKey}`,
      "content-type": "application/json",
    },
    body: JSON.stringify(args),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok) {
    throw new Error(safeText((payload as Json | null)?.message || `rpc_${response.status}`, 180));
  }
  return (payload && typeof payload === "object" ? payload : {}) as Json;
}

async function fetchVoucherCatalog(uid: string): Promise<Json> {
  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  if (!supabaseUrl || !serviceKey) throw new Error("voucher_db_not_configured");
  const headers = {
    apikey: serviceKey,
    authorization: `Bearer ${serviceKey}`,
    "content-type": "application/json",
  };
  const [vouchersRes, mineRes] = await Promise.all([
    fetch(`${supabaseUrl}/rest/v1/vouchers?select=*&status=in.(ACTIVE,EXHAUSTED,EXPIRED)&order=created_at.desc&limit=100`, { headers }),
    fetch(`${supabaseUrl}/rest/v1/user_vouchers?select=*,voucher:vouchers(*)&user_id=eq.${encodeURIComponent(uid)}&order=claimed_at.desc&limit=200`, { headers }),
  ]);
  const vouchers = vouchersRes.ok ? await vouchersRes.json().catch(() => []) : [];
  const mine = mineRes.ok ? await mineRes.json().catch(() => []) : [];
  return {
    catalog: Array.isArray(vouchers) ? vouchers : [],
    userVouchers: Array.isArray(mine) ? mine : [],
  };
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  let input: Json;
  try { input = await request.json(); } catch { return json({ error: "invalid_json" }, 400); }
  const action = safeText(input.action, 40);
  if (action === "lifecycle") {
    if (!Deno.env.get("VOUCHER_LIFECYCLE_SECRET")) return json({ error: "lifecycle_secret_not_configured" }, 503);
    if (!await matchesLifecycleSecret(request)) return json({ error: "unauthorized" }, 401);
    try { return json(await refreshVoucherLifecycle()); }
    catch { return json({ error: "voucher_lifecycle_failed" }, 500); }
  }
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ?? json({ error: "unauthorized" }, 401);
  const claims = auth.claims as Claims;
  if (action === "list_catalog") {
    try { return json(await fetchVoucherCatalog(claims.sub)); }
    catch (error) {
      const msg = error instanceof Error ? error.message : "voucher_catalog_failed";
      return json({ error: msg, message: "Katalog voucher belum dapat dimuat." }, msg === "voucher_db_not_configured" ? 503 : 500);
    }
  }
  if (action === "atomic_claim") {
    try {
      const result = await callVoucherRpc("claim_voucher_atomic", {
        p_user_id: claims.sub,
        p_code: safeText(input.code, 24).toUpperCase() || null,
        p_voucher_id: safeText(input.voucherId ?? input.voucher_id, 64) || null,
        p_device_hash: safeText(input.deviceKey ?? input.device_hash, 64).toLowerCase() || null,
      });
      if (result.ok !== true) {
        return json({
          error: result.error_code || "VOUCHER_CLAIM_FAILED",
          error_code: result.error_code || "VOUCHER_CLAIM_FAILED",
          message: result.message || "Permintaan klaim voucher gagal.",
        }, Number(result.http_status) || 409);
      }
      return json(result, 200);
    } catch (error) {
      const msg = error instanceof Error ? error.message : "voucher_claim_failed";
      return json({ error: msg, message: "Permintaan klaim voucher belum dapat diproses." }, msg === "voucher_db_not_configured" ? 503 : 500);
    }
  }
  if (action === "atomic_redeem") {
    try {
      const subtotal = Number(input.subtotal);
      if (!Number.isSafeInteger(subtotal) || subtotal < 0) {
        return json({ error: "INVALID_SUBTOTAL", message: "Nominal transaksi tidak valid." }, 400);
      }
      const result = await callVoucherRpc("redeem_voucher_atomic", {
        p_user_id: claims.sub,
        p_category: safeText(input.category, 30).toUpperCase() || "ALL",
        p_subtotal: subtotal,
        p_order_ref: safeText(input.orderRef ?? input.order_ref, 128),
        p_idempotency_key: safeText(input.idempotencyKey ?? input.idempotency_key, 128),
        p_user_voucher_id: safeText(input.userVoucherId ?? input.user_voucher_id, 64) || null,
        p_voucher_code: safeText(input.voucherCode ?? input.voucher_code, 24).toUpperCase() || null,
        p_mode: safeText(input.mode, 20).toUpperCase() === "LOCK" ? "LOCK" : "REDEEM",
      });
      if (result.ok !== true) {
        return json({
          error: result.error_code || "VOUCHER_REDEEM_FAILED",
          error_code: result.error_code || "VOUCHER_REDEEM_FAILED",
          message: result.message || "Voucher tidak dapat digunakan.",
        }, Number(result.http_status) || 409);
      }
      return json(result, 200);
    } catch (error) {
      const msg = error instanceof Error ? error.message : "voucher_redeem_failed";
      return json({ error: msg, message: "Penukaran voucher belum dapat diproses." }, msg === "voucher_db_not_configured" ? 503 : 500);
    }
  }
  if (action === "atomic_release") {
    try {
      const result = await callVoucherRpc("release_voucher_atomic", {
        p_user_id: claims.sub,
        p_user_voucher_id: safeText(input.userVoucherId ?? input.user_voucher_id, 64),
        p_order_ref: safeText(input.orderRef ?? input.order_ref, 128),
        p_idempotency_key: safeText(input.idempotencyKey ?? input.idempotency_key, 128),
      });
      if (result.ok !== true) {
        return json({
          error: result.error_code || "VOUCHER_RELEASE_FAILED",
          error_code: result.error_code || "VOUCHER_RELEASE_FAILED",
          message: result.message || "Voucher belum dapat dikembalikan.",
        }, Number(result.http_status) || 409);
      }
      return json(result, 200);
    } catch (error) {
      const msg = error instanceof Error ? error.message : "voucher_release_failed";
      return json({ error: msg, message: "Pengembalian voucher belum dapat diproses." }, msg === "voucher_db_not_configured" ? 503 : 500);
    }
  }
  if (claims.email_verified !== true) {
    return json({ error: "email_not_verified", message: "Verifikasi email Anda terlebih dahulu sebelum mengklaim voucher." }, 403);
  }
  try {
    if (action === "claim") return json(await claimVoucher(claims.sub, input));
    if (action === "list_my") return json(await listMyVouchers(claims.sub));
    if (["admin_upsert", "admin_generate", "admin_list", "admin_report"].includes(action)) {
      if (!marketingAllowed(claims)) return json({ error: "forbidden" }, 403);
      const role = String(claims.adminRole || "");
      await writeAdminAudit({ actorUid: claims.sub, actorRole: role, action, resourceType: "vouchers", metadata: input, request });
      if (action === "admin_upsert") return json(await adminUpsertVoucher(claims.sub, role, input));
      if (action === "admin_generate") return json(await adminGenerateVoucherCodes(claims.sub, role, input));
      if (action === "admin_list") return json(await adminListVouchers());
      return json(await adminGetVoucherReport());
    }
    return json({ error: "invalid_action" }, 400);
  } catch (error) {
    const message = error instanceof Error ? error.message : "voucher_request_failed";
    const statuses: Record<string, number> = {
      invalid_voucher_code: 400, invalid_device_key: 400,
      account_daily_limit: 429, device_daily_limit: 429,
      voucher_or_user_not_found: 404, user_quota_exhausted: 409, claim_history_limit_reached: 409,
      voucher_inactive_or_exhausted: 409, account_not_eligible: 403,
      firestore_service_account_not_configured: 503,
    };
    return json({ error: message, message: ({
      email_not_verified: "Verifikasi email Anda terlebih dahulu sebelum mengklaim voucher.",
      account_daily_limit: "Batas percobaan kode voucher harian akun tercapai.",
      device_daily_limit: "Batas percobaan kode voucher harian perangkat tercapai.",
      voucher_or_user_not_found: "Voucher atau akun tidak ditemukan.",
      user_quota_exhausted: "Batas klaim voucher per akun sudah tercapai.",
      claim_history_limit_reached: "Riwayat klaim voucher akun sudah terlalu besar. Hubungi bantuan untuk pemeriksaan akun.",
      voucher_inactive_or_exhausted: "Voucher tidak aktif atau kuota habis.",
      account_not_eligible: "Akun tidak memenuhi syarat klaim.",
    } as Record<string, string>)[message] || "Permintaan voucher belum dapat diproses." }, statuses[message] || 400);
  }
});
