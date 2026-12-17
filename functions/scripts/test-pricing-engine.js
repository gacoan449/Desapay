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
