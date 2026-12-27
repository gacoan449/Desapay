const DISCOUNT_TYPES = new Set(["AMOUNT", "PERCENT", "CASHBACK", "FREE_ADMIN_FEE"]);
const STATUSES = new Set(["DRAFT", "SCHEDULED", "ACTIVE", "PAUSED", "COMPLETED", "EXPIRED", "EXHAUSTED", "ARCHIVED"]);
const ALLOWED_FIELDS = new Set([
  "code", "title", "description", "discountType", "value", "maxDiscount", "budget",
  "cashbackCap", "minSubtotal", "startsAtMs", "endsAtMs", "totalQuota",
  "perUserQuota", "status", "isActive", "skus", "categories", "brands", "memberLevels",
  "kycRequirement", "requireKyc", "newUsersOnly", "daysOfWeek", "startMinute", "endMinute",
]);

function safeInteger(value: unknown, fallback: number | null = null): number | null {
  const number = Number(value);
  return Number.isSafeInteger(number) ? number : fallback;
}
export function normalizeVoucherCode(value: unknown): string {
  const code = typeof value === "string" ? value.trim().toUpperCase() : "";
  if (!/^[A-Z0-9-]{3,24}$/.test(code)) throw new Error("INVALID_VOUCHER_CODE");
  return code;
}
export function validateVoucher(input: unknown): Record<string, any> {
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new Error("INVALID_VOUCHER");
  const voucher = input as Record<string, any>;
  if (Object.keys(voucher).some((key) => !ALLOWED_FIELDS.has(key))) throw new Error("INVALID_VOUCHER_FIELD");
  const code = normalizeVoucherCode(voucher.code);
  const discountType = String(voucher.discountType || "").trim().toUpperCase();
  if (!DISCOUNT_TYPES.has(discountType)) throw new Error("INVALID_DISCOUNT_TYPE");
  const value = safeInteger(voucher.value);
  if (discountType !== "FREE_ADMIN_FEE" && (value === null || value < 1)) throw new Error("INVALID_VOUCHER_VALUE");
  if (discountType === "PERCENT" && value! > 100) throw new Error("INVALID_PERCENT");
  const startsAtMs = safeInteger(voucher.startsAtMs, 0);
  const endsAtMs = safeInteger(voucher.endsAtMs, 0);
  if (startsAtMs === null || endsAtMs === null || (endsAtMs && startsAtMs && endsAtMs <= startsAtMs)) throw new Error("INVALID_VOUCHER_WINDOW");
  const totalQuota = safeInteger(voucher.totalQuota);
  const perUserQuota = safeInteger(voucher.perUserQuota);
  if (totalQuota === null || totalQuota < 1 || perUserQuota === null || perUserQuota < 1 || perUserQuota > totalQuota) throw new Error("INVALID_VOUCHER_QUOTA");
  if (discountType === "PERCENT") {
    const maxDiscount = safeInteger(voucher.maxDiscount);
    if (maxDiscount === null || maxDiscount < 1) throw new Error("INVALID_MAX_DISCOUNT");
  }
  if (discountType === "CASHBACK") {
    const cashbackCap = safeInteger(voucher.cashbackCap, value);
    if (cashbackCap === null || cashbackCap < 1) throw new Error("INVALID_CASHBACK_CAP");
  }
  const minSubtotal = safeInteger(voucher.minSubtotal, 0);
  const budget = safeInteger(voucher.budget, 0);
  if (minSubtotal === null || minSubtotal < 0) throw new Error("INVALID_MIN_SUBTOTAL");
  if (budget === null || budget < 0) throw new Error("INVALID_BUDGET");
  for (const field of ["skus", "categories", "brands", "memberLevels"]) {
    if (voucher[field] !== undefined && (!Array.isArray(voucher[field]) || voucher[field].length > 100 ||
      voucher[field].some((item: unknown) => typeof item !== "string" || !item.trim() || item.length > 100))) {
      throw new Error("INVALID_" + field.toUpperCase());
    }
  }
  if (voucher.daysOfWeek !== undefined && (!Array.isArray(voucher.daysOfWeek) ||
    voucher.daysOfWeek.some((day: unknown) => typeof day !== "number" || !Number.isInteger(day) || day < 0 || day > 6))) {
    throw new Error("INVALID_DAYS_OF_WEEK");
  }
  const startMinute = voucher.startMinute === undefined ? null : safeInteger(voucher.startMinute);
  const endMinute = voucher.endMinute === undefined ? null : safeInteger(voucher.endMinute);
  if ((voucher.startMinute !== undefined && (startMinute === null || startMinute < 0 || startMinute > 1439)) ||
    (voucher.endMinute !== undefined && (endMinute === null || endMinute < 1 || endMinute > 1440)) ||
    (startMinute !== null && endMinute !== null && endMinute <= startMinute)) throw new Error("INVALID_TIME_WINDOW");
  if (voucher.requireKyc !== undefined && typeof voucher.requireKyc !== "boolean") throw new Error("INVALID_KYC_REQUIREMENT");
  if (voucher.newUsersOnly !== undefined && typeof voucher.newUsersOnly !== "boolean") throw new Error("INVALID_NEW_USER_REQUIREMENT");
  const kycRequirement = String(voucher.kycRequirement || (voucher.requireKyc === true ? "VERIFIED" : "ANY")).toUpperCase();
  if (!["ANY", "VERIFIED", "UNVERIFIED"].includes(kycRequirement)) throw new Error("INVALID_KYC_REQUIREMENT");
  const status = String(voucher.status || "DRAFT").toUpperCase();
  if (!STATUSES.has(status)) throw new Error("INVALID_VOUCHER_STATUS");
  return {
    ...voucher, code, discountType, value: value === null ? 0 : value,
    startsAtMs, endsAtMs, totalQuota, perUserQuota, minSubtotal, budget, status, kycRequirement,
  };
}
export function canReserveBudget(budget: unknown, spent: unknown, reserved: unknown): boolean {
  const limit = safeInteger(budget);
  const used = safeInteger(spent);
  const pending = safeInteger(reserved);
  if (limit === null || limit < 0 || used === null || used < 0 || pending === null || pending < 0) return false;
  const total = used + pending;
  return Number.isSafeInteger(total) && (limit === 0 || total <= limit);
}

export function isPublicVoucherModeAllowed(mode: unknown): boolean {
  return typeof mode === "string" && mode.trim().toUpperCase() === "LOCK";
}
export function isPublicVoucherReleaseAllowed(): boolean { return false; }
