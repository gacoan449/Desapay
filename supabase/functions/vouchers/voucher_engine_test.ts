import { normalizeVoucherCode, validateVoucher } from "./voucher_engine.ts";

Deno.test("normalizeVoucherCode trims and uppercases valid codes", () => {
  if (normalizeVoucherCode("  dp2026  ") !== "DP2026") throw new Error("normalization mismatch");
});

Deno.test("normalizeVoucherCode rejects malformed codes", () => {
  let rejected = false;
  try { normalizeVoucherCode("bad code"); } catch { rejected = true; }
  if (!rejected) throw new Error("malformed voucher code was accepted");
});

Deno.test("validateVoucher accepts a minimal fixed-amount voucher", () => {
  const voucher = validateVoucher({
    code: "DP2026",
    discountType: "AMOUNT",
    value: 1000,
    startsAtMs: 0,
    endsAtMs: 0,
    totalQuota: 10,
    perUserQuota: 1,
  });
  if (voucher.code !== "DP2026" || voucher.value !== 1000 || voucher.status !== "DRAFT") {
    throw new Error("validated voucher shape mismatch");
  }
});

Deno.test("validateVoucher rejects a per-user quota above total quota", () => {
  let rejected = false;
  try {
    validateVoucher({
      code: "DP2026",
      discountType: "AMOUNT",
      value: 1000,
      startsAtMs: 0,
      endsAtMs: 0,
      totalQuota: 2,
      perUserQuota: 3,
    });
  } catch { rejected = true; }
  if (!rejected) throw new Error("invalid quota was accepted");
});
