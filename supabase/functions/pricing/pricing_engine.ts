export type MemberLevel = "Silver" | "Gold" | "Platinum" | "Diamond";
export type PricingRule = {
  mode: "fixed" | "percent";
  value: number;
  rounding: 0 | 100 | 500;
  memberMargins?: Partial<Record<MemberLevel, { mode: "fixed" | "percent"; value: number }>>;
  startsAtMs?: number;
  fallbackRule?: PricingRule | null;
  disableLossProducts?: boolean;
  [key: string]: unknown;
};
export type ResolvedRule = { rule: PricingRule; scope: "sku" | "brand" | "category" | "global"; key: string };
export type ProductPriceResult =
  | { price: number; cost: number; margin: number; rule: ResolvedRule | null }
  | { price: null; reason: "PROVIDER_UNAVAILABLE" | "BELOW_COST"; cost?: number; disableLossProducts?: boolean };

export function safeInteger(value: unknown): number | null {
  if (value === null || value === undefined || typeof value === "boolean" ||
      (typeof value === "string" && !value.trim())) return null;
  const n = Number(value);
  return Number.isSafeInteger(n) ? n : null;
}
export function cleanText(value: unknown, max = 160): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}
export function normalizeMemberLevel(value: unknown): MemberLevel {
  const level = cleanText(value, 30).toLowerCase();
  if (level === "gold") return "Gold";
  if (level === "platinum") return "Platinum";
  if (level === "diamond") return "Diamond";
  return "Silver";
}
export function normalizeRule(input: unknown): PricingRule {
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new Error("invalid_pricing_rule");
  const raw = input as Record<string, unknown>;
  const mode = raw.mode;
  const value = safeInteger(raw.value);
  const rounding = safeInteger(raw.rounding) ?? 0;
  if ((mode !== "fixed" && mode !== "percent") || value === null || value < 0 ||
      (mode === "percent" && value > 10000) || (mode === "fixed" && value > 1_000_000_000) ||
      ![0, 100, 500].includes(rounding)) throw new Error("invalid_pricing_rule");
  const memberMargins: PricingRule["memberMargins"] = {};
  const members = raw.memberMargins && typeof raw.memberMargins === "object"
    ? raw.memberMargins as Record<string, unknown> : {};
  for (const level of ["Silver", "Gold", "Platinum", "Diamond"] as const) {
    const entry = members[level];
    if (entry == null) continue;
    if (typeof entry !== "object" || Array.isArray(entry)) throw new Error("invalid_member_margin");
    const member = entry as Record<string, unknown>;
    const memberMode = member.mode;
    const memberValue = safeInteger(member.value);
    if ((memberMode !== "fixed" && memberMode !== "percent") || memberValue === null || memberValue < 0 ||
        (memberMode === "percent" && memberValue > 10000) ||
        (memberMode === "fixed" && memberValue > 1_000_000_000)) throw new Error("invalid_member_margin");
    memberMargins[level] = { mode: memberMode, value: memberValue };
  }
  const startsAtMs = raw.startsAtMs == null ? 0 : safeInteger(raw.startsAtMs);
  if (startsAtMs === null || startsAtMs < 0) throw new Error("invalid_schedule");
  return { ...raw, mode, value, rounding: rounding as 0 | 100 | 500, memberMargins, startsAtMs } as PricingRule;
}
export function effectiveRule(rule: PricingRule | null | undefined, now = Date.now()): PricingRule | null {
  if (!rule) return null;
  const startsAt = safeInteger(rule.startsAtMs) ?? 0;
  if (startsAt > now) return effectiveRule(rule.fallbackRule, now);
  return rule;
}
export function calculatePrice(cost: number, rule: PricingRule, memberLevel: MemberLevel = "Silver"): number | null {
  if (!Number.isSafeInteger(cost) || cost < 0) return null;
  const selected = rule.memberMargins?.[memberLevel] ?? rule;
  const margin = selected.mode === "percent"
    ? Number((BigInt(cost) * BigInt(selected.value) + 99n) / 100n)
    : selected.value;
  const rounding = safeInteger(rule.rounding) ?? 0;
  let price = cost + margin;
  if (rounding > 0) price = Math.ceil(price / rounding) * rounding;
  if (!Number.isSafeInteger(price) || price < cost || price > 1_000_000_000) return null;
  return price;
}
export async function resolveRuleFromLookup(
  product: Record<string, unknown>,
  sku: string,
  lookup: (scope: "sku" | "brand" | "category" | "global", key: string) => Promise<PricingRule | null>,
  override: { scope: "sku" | "brand" | "category" | "global"; key: string; rule: PricingRule } | null = null,
  now = Date.now(),
): Promise<ResolvedRule | null> {
  const category = cleanText(product.category, 80);
  const brand = cleanText(product.brand, 100);
  const candidates: Array<["sku" | "brand" | "category" | "global", string]> =
    [["sku", sku], ["brand", brand], ["category", category], ["global", ""]];
  for (const [scope, key] of candidates) {
    if (scope !== "global" && !key) continue;
    if (override && scope === override.scope &&
        (scope === "global" || key.toLowerCase() === override.key.toLowerCase())) {
      const active = effectiveRule(override.rule, now);
      if (active) return { rule: active, scope, key };
      continue;
    }
    const active = effectiveRule(await lookup(scope, key), now);
    if (active) return { rule: active, scope, key };
  }
  return null;
}
export function trustedPriceResult(
  product: Record<string, unknown> | null,
  memberLevel: unknown,
  resolved: ResolvedRule | null,
): ProductPriceResult | null {
  if (!product || product.providerAvailable === false) return { price: null, reason: "PROVIDER_UNAVAILABLE" };
  const cost = safeInteger(product.cost ?? product.price);
  if (cost === null || cost < 0) return null;
  const levels: MemberLevel[] = ["Silver", "Gold", "Platinum", "Diamond"];
  const disableLossProducts = resolved?.rule.disableLossProducts === true;
  const prices = resolved
    ? Object.fromEntries(levels.map((level) => [level, calculatePrice(cost, resolved.rule, level)])) as Record<MemberLevel, number | null>
    : null;
  if (prices && Object.values(prices).some((price) => price === null)) return null;
  const legacyPrice = safeInteger(product.legacySellingPrice ?? product.sellingPrice ??
    product.selling_price ?? product.hargaJual ?? product.harga_jual);
  const legacyMargin = safeInteger(product.margin) ?? 0;
  const selected = prices
    ? prices[normalizeMemberLevel(memberLevel)]
    : (legacyPrice !== null && legacyPrice > 0 ? legacyPrice : cost + legacyMargin);
  if (!Number.isSafeInteger(selected) || (selected as number) <= 0 || (selected as number) < cost) {
    return { price: null, reason: "BELOW_COST", cost, disableLossProducts };
  }
  if (disableLossProducts && prices && Object.values(prices).some((price) => (price as number) <= cost)) {
    return { price: null, reason: "BELOW_COST", cost, disableLossProducts: true };
  }
  return { price: selected as number, cost, margin: (selected as number) - cost, rule: resolved };
}
export function normalizeImportItems(items: unknown): Array<{
  sku: string; margin: number | null; label: string; displayOrder: number; promoPrice: number | null;
}> {
  if (!Array.isArray(items) || !items.length || items.length > 150) throw new Error("invalid_import_size");
  const normalized = items.map((raw) => {
    const item = raw && typeof raw === "object" && !Array.isArray(raw) ? raw as Record<string, unknown> : {};
    const sku = cleanText(item.sku, 120);
    const margin = item.margin == null || item.margin === "" ? null : safeInteger(item.margin);
    const label = cleanText(item.label, 30);
    const displayOrder = safeInteger(item.displayOrder);
    const promoPrice = item.promoPrice == null || item.promoPrice === "" ? null : safeInteger(item.promoPrice);
    if (!sku || sku.includes("/") || (margin !== null && (margin < 0 || margin > 1_000_000_000)) ||
        (item.margin != null && item.margin !== "" && margin === null) ||
        !["", "Terlaris", "Promo", "Baru"].includes(label) || displayOrder === null || displayOrder < 0 ||
        (promoPrice !== null && (promoPrice <= 0 || promoPrice > 1_000_000_000)) ||
        (item.promoPrice != null && item.promoPrice !== "" && promoPrice === null)) throw new Error("invalid_import_row");
    return { sku, margin, label, displayOrder, promoPrice };
  });
  if (new Set(normalized.map((item) => item.sku)).size !== normalized.length) throw new Error("duplicate_import_sku");
  return normalized;
}
