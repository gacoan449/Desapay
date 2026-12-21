const TYPES = new Set(["AMOUNT", "PERCENT", "CASHBACK", "FREE_ADMIN_FEE"]);
const STATUSES = new Set(["DRAFT", "SCHEDULED", "ACTIVE", "PAUSED", "COMPLETED", "EXPIRED", "EXHAUSTED", "ARCHIVED"]);
const int = (v: unknown, fallback: number | null = null): number | null => {
  const n = typeof v === "number" ? v : Number(v);
  return Number.isSafeInteger(n) ? n : fallback;
};
export function normalizeVoucherCode(value: unknown): string {
  const code = typeof value === "string" ? value.trim().toUpperCase() : "";
  if (!/^[A-Z0-9-]{3,24}$/.test(code)) throw new Error("INVALID_VOUCHER_CODE");
  return code;
}
export function validateVoucher(v: Record<string, unknown>, allowStored = false): Record<string, unknown> {
  if (!v || typeof v !== "object" || Array.isArray(v)) throw new Error("INVALID_VOUCHER");
  const allowed = new Set(["code","title","description","discountType","value","maxDiscount","budget","cashbackCap","minSubtotal","startsAtMs","endsAtMs","totalQuota","perUserQuota","status","isActive","skus","categories","brands","memberLevels","kycRequirement","requireKyc","newUsersOnly","daysOfWeek","startMinute","endMinute"]);
  const stored = new Set(["claimedCount","usedCount","reservedCount","reservedBudget","redeemedCount","cashbackIssued","discountIssued","lifecycleUpdatedAt","createdAt","createdBy","updatedAt","updatedBy"]);
  if (Object.keys(v).some(k => !allowed.has(k) && !(allowStored && stored.has(k)))) throw new Error("INVALID_VOUCHER_FIELD");
  const code = normalizeVoucherCode(v.code);
  const discountType = String(v.discountType || "").trim().toUpperCase();
  if (!TYPES.has(discountType)) throw new Error("INVALID_DISCOUNT_TYPE");
  const value = int(v.value);
  if (discountType !== "FREE_ADMIN_FEE" && (value === null || value < 1)) throw new Error("INVALID_VOUCHER_VALUE");
  if (discountType === "PERCENT" && (value! > 100 || int(v.maxDiscount) === null || int(v.maxDiscount)! < 1)) throw new Error("INVALID_PERCENT_OR_MAX_DISCOUNT");
  const startsAtMs = int(v.startsAtMs, 0), endsAtMs = int(v.endsAtMs, 0);
  if (startsAtMs === null || endsAtMs === null || (endsAtMs > 0 && startsAtMs > 0 && endsAtMs <= startsAtMs)) throw new Error("INVALID_VOUCHER_WINDOW");
  const totalQuota = int(v.totalQuota), perUserQuota = int(v.perUserQuota);
  if (totalQuota === null || totalQuota < 1 || perUserQuota === null || perUserQuota < 1 || perUserQuota > totalQuota) throw new Error("INVALID_VOUCHER_QUOTA");
  const minSubtotal = int(v.minSubtotal, 0), budget = int(v.budget, 0);
  if (minSubtotal === null || minSubtotal < 0 || budget === null || budget < 0) throw new Error("INVALID_BUDGET_OR_MIN_SUBTOTAL");
  if (discountType === "CASHBACK" && (int(v.cashbackCap, value) === null || int(v.cashbackCap, value)! < 1)) throw new Error("INVALID_CASHBACK_CAP");
  for (const field of ["skus","categories","brands","memberLevels"]) {
    const x = v[field];
    if (x !== undefined && (!Array.isArray(x) || x.length > 100 || x.some(y => typeof y !== "string" || !y.trim() || y.length > 100))) throw new Error("INVALID_" + field.toUpperCase());
  }
  if (v.daysOfWeek !== undefined && (!Array.isArray(v.daysOfWeek) || v.daysOfWeek.some(x => !Number.isInteger(x) || x < 0 || x > 6))) throw new Error("INVALID_DAYS_OF_WEEK");
  const startMinute = v.startMinute === undefined ? null : int(v.startMinute);
  const endMinute = v.endMinute === undefined ? null : int(v.endMinute);
  if ((v.startMinute !== undefined && (startMinute === null || startMinute < 0 || startMinute > 1439)) || (v.endMinute !== undefined && (endMinute === null || endMinute < 1 || endMinute > 1440)) || (startMinute !== null && endMinute !== null && endMinute <= startMinute)) throw new Error("INVALID_TIME_WINDOW");
  if (v.requireKyc !== undefined && typeof v.requireKyc !== "boolean") throw new Error("INVALID_KYC_REQUIREMENT");
  if (v.newUsersOnly !== undefined && typeof v.newUsersOnly !== "boolean") throw new Error("INVALID_NEW_USER_REQUIREMENT");
  const kycRequirement = String(v.kycRequirement || (v.requireKyc === true ? "VERIFIED" : "ANY")).toUpperCase();
  if (!["ANY","VERIFIED","UNVERIFIED"].includes(kycRequirement)) throw new Error("INVALID_KYC_REQUIREMENT");
  const status = String(v.status || "DRAFT").toUpperCase();
  if (!STATUSES.has(status)) throw new Error("INVALID_VOUCHER_STATUS");
  return {...v, code, discountType, value: value ?? 0, startsAtMs, endsAtMs, totalQuota, perUserQuota, minSubtotal, budget, status, kycRequirement};
}
export function publicVoucher(code: string, d: Record<string, any>) {
  const clean = (v: unknown, max=120) => typeof v === "string" ? v.trim().slice(0,max) : "";
  return {
    code, title: clean(d.title), description: clean(d.description,500), discountType:d.discountType||"",
    value:Number.isSafeInteger(d.value)?d.value:0, maxDiscount:Number.isSafeInteger(d.maxDiscount)?d.maxDiscount:null,
    minSubtotal:Number.isSafeInteger(d.minSubtotal)?d.minSubtotal:0, budget:Number.isSafeInteger(d.budget)?d.budget:0,
    startsAtMs:Number.isSafeInteger(d.startsAtMs)?d.startsAtMs:0, endsAtMs:Number.isSafeInteger(d.endsAtMs)?d.endsAtMs:0,
    status:d.status||"DRAFT", isActive:d.isActive===true, totalQuota:d.totalQuota||0, perUserQuota:d.perUserQuota||1,
    claimedCount:d.claimedCount||0, usedCount:d.usedCount||0, reservedCount:d.reservedCount||0,
    reservedBudget:Number.isSafeInteger(d.reservedBudget)?d.reservedBudget:0, skus:Array.isArray(d.skus)?d.skus:[],
    categories:Array.isArray(d.categories)?d.categories:[], brands:Array.isArray(d.brands)?d.brands:[],
    memberLevels:Array.isArray(d.memberLevels)?d.memberLevels:[], requireKyc:d.requireKyc===true,
    kycRequirement:d.kycRequirement||(d.requireKyc===true?"VERIFIED":"ANY"), newUsersOnly:d.newUsersOnly===true,
    daysOfWeek:Array.isArray(d.daysOfWeek)?d.daysOfWeek:[], startMinute:d.startMinute??null,endMinute:d.endMinute??null,
    cashbackCap:d.cashbackCap??null,discountIssued:Number.isSafeInteger(d.discountIssued)?d.discountIssued:0,
    cashbackIssued:Number.isSafeInteger(d.cashbackIssued)?d.cashbackIssued:0,
  };
}
