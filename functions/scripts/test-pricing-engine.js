"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");

if (admin.apps.length === 0) {
  admin.initializeApp({projectId: "demo-desapay-pricing"});
}
const helpers = require("../pricingFunctions.js").__pricingTestHelpers;

test("pricing rule IDs are stable and separated by scope", () => {
  assert.equal(helpers.ruleDocId("global"), "global");
  assert.equal(helpers.ruleDocId("sku", "SKU-1"), helpers.ruleDocId("sku", "SKU-1"));
  assert.notEqual(helpers.ruleDocId("sku", "SKU-1"), helpers.ruleDocId("brand", "SKU-1"));
  assert.notEqual(helpers.ruleDocId("sku", "Sku-1"), helpers.ruleDocId("sku", "SKU-1"));
});

test("member tiers normalize to canonical server keys", () => {
  assert.equal(helpers.normalizeMemberLevel("gold"), "Gold");
  assert.equal(helpers.normalizeMemberLevel("PLATINUM"), "Platinum");
  assert.equal(helpers.normalizeMemberLevel("unknown"), "Silver");
});

test("safe integer rejects decimals, unsafe values and non-numbers", () => {
  assert.equal(helpers.safeInteger(1200), 1200);
  assert.equal(helpers.safeInteger("1200"), 1200);
  assert.equal(helpers.safeInteger(12.5), null);
  assert.equal(helpers.safeInteger(Number.MAX_SAFE_INTEGER + 1), null);
  assert.equal(helpers.safeInteger("not-a-price"), null);
  assert.equal(helpers.safeInteger(null), null);
  assert.equal(helpers.safeInteger(""), null);
});

test("fixed and percentage margins calculate with upward rounding", () => {
  assert.equal(helpers.calculatePrice(10000, {
    mode: "fixed", value: 750, rounding: 100, memberMargins: {},
  }), 10800);
  assert.equal(helpers.calculatePrice(10000, {
    mode: "percent", value: 5, rounding: 500, memberMargins: {},
  }), 10500);
});

test("member-specific margin overrides base margin", () => {
  assert.equal(helpers.calculatePrice(10000, {
    mode: "fixed", value: 500, rounding: 0,
    memberMargins: {Gold: {mode: "fixed", value: 1000}},
  }, "Gold"), 11000);
  assert.equal(helpers.calculatePrice(10000, {
    mode: "fixed", value: 500, rounding: 0,
    memberMargins: {Gold: {mode: "fixed", value: 1000}},
  }, "Silver"), 10500);
});

test("zero margin is valid but negative or overflowing prices are rejected", () => {
  assert.equal(helpers.calculatePrice(10000, {
    mode: "fixed", value: 0, rounding: 0, memberMargins: {},
  }), 10000);
  assert.equal(helpers.calculatePrice(10000, {
    mode: "fixed", value: -1, rounding: 0, memberMargins: {},
  }), null);
  assert.equal(helpers.calculatePrice(10000, {
    mode: "fixed", value: 100000000000, rounding: 0, memberMargins: {},
  }), null);
});

test("provider mapping validates SKU and integer cost", () => {
  const mapped = helpers.mapProviderProduct({
    buyer_sku_code: "TELKOMSEL10",
    product_name: "Pulsa Telkomsel 10K",
    price: 9500,
    brand: "TELKOMSEL",
    category: "Pulsa",
    buyer_product_status: true,
    seller_product_status: true,
  });
  assert.equal(mapped.sku, "TELKOMSEL10");
  assert.equal(mapped.cost, 9500);
  assert.equal(mapped.providerAvailable, true);
  assert.equal(helpers.mapProviderProduct({
    buyer_sku_code: "BAD/SKU", price: 1000,
  }), null);
  assert.equal(helpers.mapProviderProduct({
    buyer_sku_code: "BADPRICE", price: 1000.5,
  }), null);
});

test("margin validation rejects negative and unsupported values", () => {
  assert.throws(() => helpers.normalizeRule({
    mode: "fixed", value: -1, rounding: 0,
  }));
  assert.throws(() => helpers.normalizeRule({
    mode: "percent", value: 10001, rounding: 0,
  }));
  assert.throws(() => helpers.normalizeRule({
    mode: "fixed", value: 100, rounding: 250,
  }));
});

test("trusted price resolves SKU > brand > category > global", async () => {
  const product = {cost: 10000, brand: "Brand A", category: "Pulsa"};
  const rows = {
    sku: {mode: "fixed", value: 4000, rounding: 0, memberMargins: {}},
    brand: {mode: "fixed", value: 3000, rounding: 0, memberMargins: {}},
    category: {mode: "fixed", value: 2000, rounding: 0, memberMargins: {}},
    global: {mode: "fixed", value: 1000, rounding: 0, memberMargins: {}},
  };
  const lookup = async (scope) => rows[scope] || null;
  const resolved = await helpers.resolveRuleFromLookup(product, "SKU-1", lookup);
  assert.equal(resolved.scope, "sku");
  delete rows.sku;
  assert.equal((await helpers.resolveRuleFromLookup(product, "SKU-1", lookup)).scope, "brand");
  delete rows.brand;
  assert.equal((await helpers.resolveRuleFromLookup(product, "SKU-1", lookup)).scope, "category");
  delete rows.category;
  assert.equal((await helpers.resolveRuleFromLookup(product, "SKU-1", lookup)).scope, "global");
});

test("trusted price computes all member levels and rejects below-cost/provider-unavailable", () => {
  const resolvedRule = {scope: "sku", rule: {
    mode: "fixed", value: 1000, rounding: 100, memberMargins: {
      Gold: {mode: "fixed", value: 1500},
      Platinum: {mode: "fixed", value: 2000},
      Diamond: {mode: "fixed", value: 2500},
    },
  }};
  const expected = {Silver: 11000, Gold: 11500, Platinum: 12000, Diamond: 12500};
  for (const level of Object.keys(expected)) {
    assert.equal(helpers.trustedPriceResult({cost: 10000, providerAvailable: true}, level, resolvedRule).price, expected[level]);
  }
  assert.equal(helpers.trustedPriceResult({cost: 10000, sellingPrice: 9000, providerAvailable: true}, "Silver", null).reason, "BELOW_COST");
  assert.equal(helpers.trustedPriceResult({cost: 10000, providerAvailable: false}, "Silver", resolvedRule).reason, "PROVIDER_UNAVAILABLE");
});

test("scheduled rule falls back before activation and becomes effective at start", () => {
  const now = 1_800_000_000_000;
  const scheduled = {mode: "fixed", value: 5000, rounding: 0, startsAtMs: now + 1000,
    fallbackRule: {mode: "fixed", value: 1000, rounding: 0, startsAtMs: 0}};
  assert.equal(helpers.effectiveRule(scheduled, now).value, 1000);
  assert.equal(helpers.effectiveRule(scheduled, now + 1000).value, 5000);
});

test("finance access accepts TOTP finance and TOTP Super Admin only", () => {
  assert.equal(helpers.validateFinanceToken({adminRole: "finance", firebase: {sign_in_second_factor: "totp"}}), "finance");
  assert.equal(helpers.validateFinanceToken({adminRole: "super_admin", firebase: {sign_in_second_factor: "totp"}}), "super_admin");
  for (const adminRole of ["cs", "marketing", "ops", "user", undefined]) {
    assert.equal(helpers.validateFinanceToken({adminRole, firebase: {sign_in_second_factor: "totp"}}), null);
  }
  assert.equal(helpers.validateFinanceToken({adminRole: "finance"}), null);
  assert.equal(helpers.validateFinanceToken({adminRole: "finance", firebase: {sign_in_second_factor: "phone"}}), null);
  assert.equal(helpers.validateFinanceToken({adminRole: "super_admin"}), null);
  assert.equal(helpers.validateFinanceToken({adminRole: "super_admin", firebase: {sign_in_second_factor: "phone"}}), null);
});

test("rollback rejects when current rule version changed", () => {
  assert.equal(helpers.rollbackVersionMatches({version: 4}, {nextRuleVersion: 4}), true);
  assert.equal(helpers.rollbackVersionMatches({version: 5}, {nextRuleVersion: 4}), false);
  assert.equal(helpers.rollbackVersionMatches(null, {nextRuleVersion: 4}), false);
});

test("Excel import rejects the entire batch when any row is invalid", () => {
  const valid = {sku: "SKU-1", margin: 1000, label: "Promo", displayOrder: 1, promoPrice: 12000};
  assert.equal(helpers.normalizeImportItems([valid]).length, 1);
  assert.throws(() => helpers.normalizeImportItems([
    valid, {sku: "SKU-2", margin: "bukan-angka", label: "", displayOrder: 0, promoPrice: null},
  ]), /tidak valid/);
  assert.throws(() => helpers.normalizeImportItems([
    valid, {...valid, sku: "SKU-1"},
  ]), /duplikat/);
});

test("legacy trusted price falls back sellingPrice before cost plus margin", () => {
  assert.equal(helpers.trustedPriceResult({
    cost: 10000, sellingPrice: 12500, margin: 3000, providerAvailable: true,
  }, "Silver", null).price, 12500);
  assert.equal(helpers.trustedPriceResult({
    cost: 10000, margin: 1500, providerAvailable: true,
  }, "Silver", null).price, 11500);
});

test("two concurrent Digiflazz sync calls cannot acquire the same lock", async () => {
  let state = null;
  let queue = Promise.resolve();
  const runTransaction = (callback) => {
    const operation = queue.then(async () => callback({
      get: async () => ({exists: state !== null, data: () => state || {}}),
      set: (_ref, value, options) => {
        state = options && options.merge ? {...(state || {}), ...value} : value;
      },
    }));
    queue = operation.catch(() => {});
    return operation;
  };
  const lockRef = {id: "pricing_sync"};
  const now = 1_800_000_000_000;
  const results = await Promise.all([
    helpers.tryAcquireSyncLock(runTransaction, lockRef, "run-a", now),
    helpers.tryAcquireSyncLock(runTransaction, lockRef, "run-b", now),
  ]);
  assert.deepEqual(results.sort(), [false, true]);
  assert.ok(state.lockUntil > now);
  assert.ok(["run-a", "run-b"].includes(state.lockOwner));
});
