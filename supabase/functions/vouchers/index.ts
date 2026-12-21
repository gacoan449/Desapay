import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import {
  beginTransaction,
  commitTransaction,
  createWrite,
  decodeDocument,
  documentId,
  getDocument,
  queryDocuments,
  rollbackTransaction,
  updateWrite,
} from "../_shared/firestore_rest.ts";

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
  if (claims.adminRole === "marketing") return true;
  if (claims.adminRole !== "super_admin") return false;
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
  const limitId = await sha256(uid + "\\n" + dayKey);
  const deviceLimitId = await sha256(deviceKey + "\\n" + dayKey);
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

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ?? json({ error: "unauthorized" }, 401);
  const claims = auth.claims as Claims;
  if (claims.email_verified !== true) {
    return json({ error: "email_not_verified", message: "Verifikasi email Anda terlebih dahulu sebelum mengklaim voucher." }, 403);
  }
  let input: Json;
  try { input = await request.json(); } catch { return json({ error: "invalid_json" }, 400); }
  const action = safeText(input.action, 40);
  try {
    if (action === "claim") return json(await claimVoucher(claims.sub, input));
    if (action === "list_my") return json(await listMyVouchers(claims.sub));
    if (action === "admin_upsert" || action === "admin_generate" ||
        action === "admin_list" || action === "admin_report" || action === "lifecycle") {
      if (!marketingAllowed(claims)) return json({ error: "forbidden" }, 403);
      return json({ error: "action_not_migrated", action }, 501);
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
