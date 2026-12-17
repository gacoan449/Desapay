"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const {normalizeVoucherCode, validateVoucher, isEligible, calculateVoucherBenefit, canReserveBudget} = require("../voucherEngine");

const active = {
  code: "HEMAT10", discountType: "PERCENT", value: 10, maxDiscount: 5000,
  startsAtMs: 0, endsAtMs: 0, totalQuota: 100, perUserQuota: 1,
  status: "ACTIVE", isActive: true,
};

test("normalizes and validates voucher codes", () => {
  assert.equal(normalizeVoucherCode(" hemat10 "), "HEMAT10");
  assert.throws(() => normalizeVoucherCode("bad code"), /INVALID_VOUCHER_CODE/);
});

test("rejects malformed voucher definitions and unsafe quota/value", () => {
  assert.throws(() => validateVoucher({...active, value: 101}), /INVALID_PERCENT/);
  assert.throws(() => validateVoucher({...active, totalQuota: 0}), /INVALID_VOUCHER_QUOTA/);
  assert.throws(() => validateVoucher({...active, maxDiscount: 0}), /INVALID_MAX_DISCOUNT/);
  assert.throws(() => validateVoucher({...active, daysOfWeek: [7]}), /INVALID_DAYS_OF_WEEK/);
  assert.throws(() => validateVoucher({...active, startMinute: 900, endMinute: 800}), /INVALID_TIME_WINDOW/);
  assert.throws(() => validateVoucher({...active, adminOnlyBypass: true}), /INVALID_VOUCHER_FIELD/);
  assert.throws(() => validateVoucher({...active, usedCount: 1}), /INVALID_VOUCHER_FIELD/);
  assert.equal(validateVoucher({...active, usedCount: 1}, {allowStoredFields: true}).usedCount, 1);
});

test("reserves promo budget atomically and treats zero as unlimited", () => {
  assert.equal(canReserveBudget({budget: 10000, spent: 3000, reserved: 2000, benefit: 5000}), true);
  assert.equal(canReserveBudget({budget: 10000, spent: 3000, reserved: 2000, benefit: 5001}), false);
  assert.equal(canReserveBudget({budget: 0, spent: 3000, reserved: 2000, benefit: 5001}), true);
  assert.equal(canReserveBudget({budget: 10000, spent: Number.MAX_SAFE_INTEGER, reserved: 1, benefit: 1}), false);
  assert.equal(canReserveBudget({budget: -1, spent: 0, reserved: 0, benefit: 1}), false);
});

test("calculates percentage discount with integer rupiah rounding and cap", () => {
  assert.deepEqual(calculateVoucherBenefit(active, {subtotal: 12345, adminFee: 1000}), {
    discount: 1234, cashback: 0, adminFeeDiscount: 0, payable: 12111, totalBenefit: 1234,
  });
  assert.equal(calculateVoucherBenefit({...active, maxDiscount: 500}, {subtotal: 12345}).discount, 500);
});

test("supports nominal discount, cashback, and free admin fee", () => {
  assert.equal(calculateVoucherBenefit({...active, discountType: "AMOUNT", value: 20000}, {subtotal: 10000}).payable, 0);
  assert.equal(calculateVoucherBenefit({...active, discountType: "CASHBACK", value: 2000}, {subtotal: 10000}).cashback, 2000);
  assert.equal(calculateVoucherBenefit({...active, discountType: "FREE_ADMIN_FEE"}, {subtotal: 10000, adminFee: 1500}).adminFeeDiscount, 1500);
  assert.throws(() => calculateVoucherBenefit({...active, discountType: "FREE_ADMIN_FEE"}, {subtotal: 10000}), /NO_ADMIN_FEE_TO_WAIVE/);
});

test("checks active window, quota, minimum subtotal, SKU, member, KYC, and new-user conditions", () => {
  const context = {subtotal: 20000, user: {member: "Gold", kycStatus: "APPROVED", isNewUser: true}, product: {sku: "PLN20", category: "PLN"}};
  assert.equal(isEligible(active, context, Date.now()).eligible, true);
  assert.equal(isEligible({...active, minSubtotal: 30000}, context).reason, "MIN_SUBTOTAL");
  assert.equal(isEligible({...active, skus: ["PULSA10"]}, context).reason, "SKU_NOT_ALLOWED");
  assert.equal(isEligible({...active, memberLevels: ["Platinum"]}, context).reason, "MEMBER_LEVEL");
  assert.equal(isEligible({...active, brands: ["TELKOMSEL"]}, context).reason, "BRAND_NOT_ALLOWED");
  assert.equal(isEligible({...active, kycRequirement: "VERIFIED"}, {...context, user: {member: "Gold"}}).reason, "KYC_REQUIRED");
  assert.equal(isEligible({...active, kycRequirement: "UNVERIFIED"}, context).reason, "KYC_ALREADY_VERIFIED");
  assert.equal(isEligible({...active, newUsersOnly: true}, {...context, user: {member: "Gold"}}).reason, "NEW_USER_ONLY");
  assert.equal(isEligible({...active, usedCount: 100}, context).reason, "QUOTA_EXHAUSTED");
});
