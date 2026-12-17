"use strict";

const DISCOUNT_TYPES = new Set(["AMOUNT", "PERCENT", "CASHBACK", "FREE_ADMIN_FEE"]);
const STATUSES = new Set(["DRAFT", "SCHEDULED", "ACTIVE", "PAUSED", "COMPLETED", "EXPIRED", "EXHAUSTED", "ARCHIVED"]);

function safeInteger(value, fallback = null) {
  const number = Number(value);
  return Number.isSafeInteger(number) ? number : fallback;
}

function normalizeVoucherCode(value) {
  const code = typeof value === "string" ? value.trim().toUpperCase() : "";
  if (!/^[A-Z0-9-]{3,24}$/.test(code)) throw new Error("INVALID_VOUCHER_CODE");
  return code;
}

function validateVoucher(voucher, {allowStoredFields = false} = {}) {
  if (!voucher || typeof voucher !== "object" || Array.isArray(voucher)) {
    throw new Error("INVALID_VOUCHER");
  }
  const allowedFields = new Set([
    "code", "title", "description", "discountType", "value", "maxDiscount", "budget",
    "cashbackCap", "minSubtotal", "startsAtMs", "endsAtMs", "totalQuota",
    "perUserQuota", "status", "isActive", "skus", "categories", "brands", "memberLevels", "kycRequirement",
    "requireKyc", "newUsersOnly", "daysOfWeek", "startMinute", "endMinute",
  ]);
  const storedFields = new Set([
    "claimedCount", "usedCount", "reservedCount", "reservedBudget", "redeemedCount", "cashbackIssued", "discountIssued", "lifecycleUpdatedAt",
    "createdAt", "createdBy", "updatedAt", "updatedBy",
  ]);
  if (Object.keys(voucher).some((key) =>
    !allowedFields.has(key) && !(allowStoredFields && storedFields.has(key)))) {
    throw new Error("INVALID_VOUCHER_FIELD");
  }
  const code = normalizeVoucherCode(voucher.code);
  const discountType = String(voucher.discountType || "").trim().toUpperCase();
  if (!DISCOUNT_TYPES.has(discountType)) throw new Error("INVALID_DISCOUNT_TYPE");
  const value = safeInteger(voucher.value);
  if (discountType !== "FREE_ADMIN_FEE" && (value === null || value < 1)) {
    throw new Error("INVALID_VOUCHER_VALUE");
  }
  if (discountType === "PERCENT" && value > 100) throw new Error("INVALID_PERCENT");
  const startsAt = safeInteger(voucher.startsAtMs, 0);
  const endsAt = safeInteger(voucher.endsAtMs, 0);
  if (startsAt === null || endsAt === null || (endsAt && startsAt && endsAt <= startsAt)) {
    throw new Error("INVALID_VOUCHER_WINDOW");
  }
  const totalQuota = safeInteger(voucher.totalQuota);
  const perUserQuota = safeInteger(voucher.perUserQuota);
  if (totalQuota === null || totalQuota < 1 || perUserQuota === null ||
      perUserQuota < 1 || perUserQuota > totalQuota) {
    throw new Error("INVALID_VOUCHER_QUOTA");
  }
  if (discountType === "PERCENT") {
    const maxDiscount = safeInteger(voucher.maxDiscount);
    if (maxDiscount === null || maxDiscount < 1) throw new Error("INVALID_MAX_DISCOUNT");
  }
  if (discountType === "CASHBACK") {
    const cashbackCap = safeInteger(voucher.cashbackCap, value);
    if (cashbackCap === null || cashbackCap < 1) throw new Error("INVALID_CASHBACK_CAP");
  }
  const minSubtotal = safeInteger(voucher.minSubtotal, 0);
  if (minSubtotal === null || minSubtotal < 0) throw new Error("INVALID_MIN_SUBTOTAL");
  const budget = safeInteger(voucher.budget, 0);
  if (budget === null || budget < 0) throw new Error("INVALID_BUDGET");
  for (const field of ["skus", "categories", "brands", "memberLevels"]) {
    if (voucher[field] !== undefined &&
        (!Array.isArray(voucher[field]) || voucher[field].length > 100 ||
         voucher[field].some((item) => typeof item !== "string" || !item.trim() || item.length > 100))) {
      throw new Error("INVALID_" + field.toUpperCase());
    }
  }
  if (voucher.daysOfWeek !== undefined &&
      (!Array.isArray(voucher.daysOfWeek) ||
       voucher.daysOfWeek.some((day) => !Number.isInteger(day) || day < 0 || day > 6))) {
    throw new Error("INVALID_DAYS_OF_WEEK");
  }
  const startMinute = voucher.startMinute === undefined ? null : safeInteger(voucher.startMinute);
  const endMinute = voucher.endMinute === undefined ? null : safeInteger(voucher.endMinute);
  if ((voucher.startMinute !== undefined && (startMinute === null || startMinute < 0 || startMinute > 1439)) ||
      (voucher.endMinute !== undefined && (endMinute === null || endMinute < 1 || endMinute > 1440)) ||
      (startMinute !== null && endMinute !== null && endMinute <= startMinute)) {
    throw new Error("INVALID_TIME_WINDOW");
  }
  if (voucher.requireKyc !== undefined && typeof voucher.requireKyc !== "boolean") {
    throw new Error("INVALID_KYC_REQUIREMENT");
  }
  if (voucher.newUsersOnly !== undefined && typeof voucher.newUsersOnly !== "boolean") {
    throw new Error("INVALID_NEW_USER_REQUIREMENT");
  }
  const kycRequirement = String(voucher.kycRequirement || (voucher.requireKyc === true ? "VERIFIED" : "ANY")).toUpperCase();
  if (!["ANY", "VERIFIED", "UNVERIFIED"].includes(kycRequirement)) {
    throw new Error("INVALID_KYC_REQUIREMENT");
  }
  const status = String(voucher.status || "DRAFT").toUpperCase();
  if (!STATUSES.has(status)) throw new Error("INVALID_VOUCHER_STATUS");
  return {
    ...voucher,
    code,
    discountType,
    value: value === null ? 0 : value,
    startsAtMs: startsAt,
    endsAtMs: endsAt,
    totalQuota,
    perUserQuota,
    minSubtotal,
    status,
  };
}

function canReserveBudget({budget, spent = 0, reserved = 0, benefit = 0}) {
  const limit = safeInteger(budget);
  const used = safeInteger(spent);
  const pending = safeInteger(reserved);
  const next = safeInteger(benefit);
  if (limit === null || limit < 0 || used === null || used < 0 ||
      pending === null || pending < 0 || next === null || next < 0) return false;
  const total = used + pending + next;
  if (!Number.isSafeInteger(total)) return false;
  return limit === 0 || total <= limit;
}

function jakartaParts(timestamp) {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Jakarta",
    weekday: "short",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(new Date(timestamp));
  return Object.fromEntries(parts.map((part) => [part.type, part.value]));
}

function isEligible(voucherInput, context, now = Date.now()) {
  const voucher = validateVoucher(voucherInput, {allowStoredFields: true});
  const user = context && context.user || {};
  const product = context && context.product || {};
  const subtotal = safeInteger(context && context.subtotal);
  const nowMs = safeInteger(now);
  if (nowMs === null || subtotal === null || subtotal < 0) return {eligible: false, reason: "INVALID_CONTEXT"};
  if (voucher.status !== "ACTIVE" || voucher.isActive !== true) return {eligible: false, reason: "INACTIVE"};
  if (voucher.startsAtMs && nowMs < voucher.startsAtMs) return {eligible: false, reason: "NOT_STARTED"};
  if (voucher.endsAtMs && nowMs >= voucher.endsAtMs) return {eligible: false, reason: "EXPIRED"};
  if (safeInteger(voucher.usedCount, 0) >= voucher.totalQuota) return {eligible: false, reason: "QUOTA_EXHAUSTED"};
  if (subtotal < safeInteger(voucher.minSubtotal, 0)) return {eligible: false, reason: "MIN_SUBTOTAL"};
  const allowedSkus = Array.isArray(voucher.skus) ? voucher.skus : [];
  if (allowedSkus.length && !allowedSkus.some((value) => value.toUpperCase() === String(product.sku || "").toUpperCase())) return {eligible: false, reason: "SKU_NOT_ALLOWED"};
  const allowedCategories = Array.isArray(voucher.categories) ? voucher.categories : [];
  if (allowedCategories.length && !allowedCategories.some((value) => value.toUpperCase() === String(product.category || "").toUpperCase())) return {eligible: false, reason: "CATEGORY_NOT_ALLOWED"};
  const allowedBrands = Array.isArray(voucher.brands) ? voucher.brands : [];
  if (allowedBrands.length && !allowedBrands.some((value) => value.toUpperCase() === String(product.brand || "").toUpperCase())) return {eligible: false, reason: "BRAND_NOT_ALLOWED"};
  const levels = Array.isArray(voucher.memberLevels) ? voucher.memberLevels : [];
  if (levels.length && !levels.some((value) => value.toLowerCase() === String(user.member || "Silver").toLowerCase())) return {eligible: false, reason: "MEMBER_LEVEL"};
  const kycStatus = String(user.kycStatus || "BELUM").trim().toUpperCase();
  const isVerified = ["APPROVED", "TERVERIFIKASI", "VERIFIED"].includes(kycStatus);
  const requirement = voucher.kycRequirement || (voucher.requireKyc === true ? "VERIFIED" : "ANY");
  if (requirement === "VERIFIED" && !isVerified) return {eligible: false, reason: "KYC_REQUIRED"};
  if (requirement === "UNVERIFIED" && isVerified) return {eligible: false, reason: "KYC_ALREADY_VERIFIED"};
  if (voucher.newUsersOnly === true && user.isNewUser !== true) return {eligible: false, reason: "NEW_USER_ONLY"};
  const days = Array.isArray(voucher.daysOfWeek) ? voucher.daysOfWeek : [];
  const local = jakartaParts(nowMs);
  const day = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].indexOf(local.weekday);
  if (days.length && !days.includes(day)) return {eligible: false, reason: "DAY_NOT_ALLOWED"};
  const minuteOfDay = Number(local.hour) * 60 + Number(local.minute);
  if (voucher.startMinute !== undefined && minuteOfDay < safeInteger(voucher.startMinute, 0)) return {eligible: false, reason: "TIME_NOT_STARTED"};
  if (voucher.endMinute !== undefined && minuteOfDay >= safeInteger(voucher.endMinute, 1440)) return {eligible: false, reason: "TIME_ENDED"};
  return {eligible: true, voucher};
}

function calculateVoucherBenefit(voucherInput, {subtotal, adminFee = 0}) {
  const voucher = validateVoucher(voucherInput, {allowStoredFields: true});
  const base = safeInteger(subtotal);
  const fee = safeInteger(adminFee);
  if (base === null || base < 0 || fee === null || fee < 0) throw new Error("INVALID_CALCULATION_INPUT");
  if (voucher.discountType === "FREE_ADMIN_FEE") {
    if (fee < 1) throw new Error("NO_ADMIN_FEE_TO_WAIVE");
    return {discount: 0, cashback: 0, adminFeeDiscount: fee, payable: base, totalBenefit: fee};
  }
  if (voucher.discountType === "CASHBACK") {
    const cap = safeInteger(voucher.cashbackCap, voucher.value);
    const cashback = Math.min(voucher.value, cap);
    return {discount: 0, cashback, adminFeeDiscount: 0, payable: base + fee, totalBenefit: cashback};
  }
  const raw = voucher.discountType === "AMOUNT"
    ? voucher.value
    : Number((BigInt(base) * BigInt(voucher.value)) / 100n);
  const cap = voucher.discountType === "PERCENT" ? safeInteger(voucher.maxDiscount) : base + fee;
  const discount = Math.min(base + fee, raw, cap);
  return {discount, cashback: 0, adminFeeDiscount: 0, payable: base + fee - discount, totalBenefit: discount};
}

module.exports = {
  DISCOUNT_TYPES,
  STATUSES,
  normalizeVoucherCode,
  validateVoucher,
  isEligible,
  calculateVoucherBenefit,
  canReserveBudget,
};
