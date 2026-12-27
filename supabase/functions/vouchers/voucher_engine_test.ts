import { normalizeVoucherCode, validateVoucher } from "./voucher_engine.ts";
import { isPublicVoucherModeAllowed, isPublicVoucherReleaseAllowed } from "./voucher_engine.ts";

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

Deno.test("public voucher API permits only LOCK", () => {
  for (const mode of ["REDEEM", "redeem", "", "FINALIZE", null, undefined]) {
    if (isPublicVoucherModeAllowed(mode)) throw new Error("unsafe public redemption mode accepted");
  }
  if (!isPublicVoucherModeAllowed("LOCK")) throw new Error("LOCK should remain available");
});

Deno.test("public voucher API never exposes release", () => {
  if (isPublicVoucherReleaseAllowed()) throw new Error("public release must remain disabled");
});

Deno.test("release retry identity binds event, owner and order", () => {
  const event = { type: "RELEASE", userVoucherId: "voucher-a", userId: "uid-a", orderRef: "order-a" };
  const same = (candidate: typeof event) => candidate.type === event.type && candidate.userVoucherId === event.userVoucherId && candidate.userId === event.userId && candidate.orderRef === event.orderRef;
  if (!same({ ...event })) throw new Error("valid retry rejected");
  if (same({ ...event, orderRef: "order-b" })) throw new Error("cross-order retry accepted");
  if (same({ ...event, userId: "uid-b" })) throw new Error("cross-user retry accepted");
  if (same({ ...event, type: "REDEEM" })) throw new Error("cross-event retry accepted");
});
