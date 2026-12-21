import { assertEquals, assertThrows } from "jsr:@std/assert";
import { normalizeVoucherCode, validateVoucher, publicVoucher } from "../../_shared/voucher_engine.ts";

const valid = {
  code: "HEMAT10",
  title: "Hemat 10",
  discountType: "PERCENT",
  value: 10,
  maxDiscount: 5000,
  minSubtotal: 10000,
  budget: 100000,
  startsAtMs: 0,
  endsAtMs: 0,
  totalQuota: 100,
  perUserQuota: 1,
  status: "ACTIVE",
  isActive: true,
};

Deno.test("normalizes voucher codes", () => {
  assertEquals(normalizeVoucherCode(" hemat10 "), "HEMAT10");
});
Deno.test("rejects malformed voucher codes", () => {
  assertThrows(() => normalizeVoucherCode("x"));
});
Deno.test("validates a percent voucher", () => {
  const value = validateVoucher(valid);
  assertEquals(value.code, "HEMAT10");
  assertEquals(value.discountType, "PERCENT");
  assertEquals(value.kycRequirement, "ANY");
});
Deno.test("rejects percentage above 100", () => {
  assertThrows(() => validateVoucher({...valid, value: 101}));
});
Deno.test("rejects quota per user greater than total quota", () => {
  assertThrows(() => validateVoucher({...valid, totalQuota: 2, perUserQuota: 3}));
});
Deno.test("rejects unapproved stored fields on admin writes", () => {
  assertThrows(() => validateVoucher({...valid, claimedCount: 0}));
});
Deno.test("public voucher serialization excludes private fields", () => {
  const result = publicVoucher("HEMAT10", {...valid, createdBy: "private-uid", updatedBy: "private-uid"});
  assertEquals(result.code, "HEMAT10");
  assertEquals("createdBy" in result, false);
});
