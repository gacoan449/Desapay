import {
  calculatePrice, effectiveRule, normalizeImportItems, normalizeRule,
  resolveRuleFromLookup, trustedPriceResult,
} from "./pricing_engine.ts";

Deno.test("pricing precedence resolves SKU before brand/category/global", async () => {
  const calls: string[] = [];
  const rule = normalizeRule({ mode: "fixed", value: 2500, rounding: 0 });
  const result = await resolveRuleFromLookup(
    { category: "Pulsa", brand: "Telkomsel" }, "TSEL10",
    async (scope, key) => { calls.push(scope + ":" + key); return scope === "brand" ? rule : null; },
  );
  if (result?.scope !== "brand" || calls.join("|") !== "sku:TSEL10|brand:Telkomsel") {
    throw new Error("rule precedence mismatch");
  }
});

Deno.test("member margins and Rp100/Rp500 rounding use integer rupiah", () => {
  const rule = normalizeRule({
    mode: "fixed", value: 1000, rounding: 500,
    // Legacy percent values are whole percentage points: 5 means 5%, not 0.5%.
    memberMargins: { Gold: { mode: "fixed", value: 1500 }, Diamond: { mode: "percent", value: 5 } },
  });
  if (calculatePrice(10000, rule, "Silver") !== 11000) throw new Error("Silver rounding mismatch");
  if (calculatePrice(10000, rule, "Gold") !== 11500) throw new Error("Gold rounding mismatch");
  if (calculatePrice(10000, rule, "Diamond") !== 10500) throw new Error("Diamond rounding mismatch");
});

Deno.test("scheduled rule falls back until start time", () => {
  const fallback = normalizeRule({ mode: "fixed", value: 1000, rounding: 0 });
  const scheduled = normalizeRule({ mode: "fixed", value: 3000, rounding: 0, startsAtMs: 2000, fallbackRule: fallback });
  if (effectiveRule(scheduled, 1999)?.value !== 1000) throw new Error("fallback not used");
  if (effectiveRule(scheduled, 2000)?.value !== 3000) throw new Error("scheduled rule not activated");
});

Deno.test("below-cost and provider unavailable are rejected", () => {
  const below = trustedPriceResult({ cost: 10000, sellingPrice: 9000 }, "Silver", null);
  if (!below || below.price !== null || below.reason !== "BELOW_COST") throw new Error("below-cost accepted");
  const unavailable = trustedPriceResult({ cost: 10000, providerAvailable: false }, "Silver", null);
  if (!unavailable || unavailable.price !== null || unavailable.reason !== "PROVIDER_UNAVAILABLE") throw new Error("provider unavailable accepted");
});

Deno.test("import rejects duplicate SKUs and accepts valid rows", () => {
  const valid = normalizeImportItems([{ sku: "SKU1", margin: 1000, label: "Promo", displayOrder: 1, promoPrice: 12000 }]);
  if (valid.length !== 1 || valid[0].sku !== "SKU1") throw new Error("valid import rejected");
  let rejected = false;
  try { normalizeImportItems([{ sku: "SKU1", margin: 1, label: "", displayOrder: 0 }, { sku: "SKU1", margin: 2, label: "", displayOrder: 1 }]); }
  catch { rejected = true; }
  if (!rejected) throw new Error("duplicate SKU accepted");
});
