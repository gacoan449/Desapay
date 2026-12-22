import { applyProviderEvent, assertReservationInvariant, assertSameIdempotentRequest, assertWalletBalanceInvariant } from "./transaction_state.ts";

const base = { idempotencyKey: "idem-1", requestHash: "hash-1", status: "SUBMITTING" as const, reservedAmount: 12000, debitApplied: false, reversalApplied: false };

Deno.test("same idempotency key and payload reuse; changed payload rejects", () => {
  assertSameIdempotentRequest(base, "idem-1", "hash-1");
  let rejected = false;
  try { assertSameIdempotentRequest(base, "idem-1", "hash-2"); } catch { rejected = true; }
  if (!rejected) throw new Error("changed payload accepted");
});

Deno.test("duplicate provider event is idempotent and success is terminal", () => {
  const first = applyProviderEvent(base, { id: "evt-1", status: "SUCCESS", providerReference: "prov-1" });
  const duplicate = applyProviderEvent(first.transaction, { id: "evt-1", status: "SUCCESS", providerReference: "prov-1" });
  if (first.transaction.status !== "SUCCEEDED" || duplicate.changed || duplicate.reason !== "duplicate_event") throw new Error("event dedupe failed");
  const lateFailure = applyProviderEvent(first.transaction, { id: "evt-2", status: "FAILED" });
  if (lateFailure.changed || lateFailure.reason !== "terminal_state") throw new Error("terminal transaction regressed");
});

Deno.test("ambiguous and failed provider outcomes never auto reverse a debit", () => {
  const unknown = applyProviderEvent(base, { id: "evt-u", status: "UNKNOWN" });
  if (unknown.transaction.status !== "UNKNOWN" || unknown.transaction.reservedAmount !== 12000) throw new Error("unknown did not retain reservation");
  const debited = { ...base, debitApplied: true };
  const failed = applyProviderEvent(debited, { id: "evt-f", status: "FAILED" });
  if (failed.transaction.status !== "MANUAL_REVIEW" || failed.transaction.reversalApplied) throw new Error("failure auto-reversed debit");
});

Deno.test("reservation invariants reject reversal without debit and unknown without held funds", () => {
  for (const tx of [
    { ...base, reversalApplied: true },
    { ...base, status: "UNKNOWN" as const, reservedAmount: 0 },
    { ...base, status: "REVERSED" as const, reversalApplied: false },
  ]) {
    let rejected = false;
    try { assertReservationInvariant(tx); } catch { rejected = true; }
    if (!rejected) throw new Error("invalid ledger state accepted");
  }
});

Deno.test("provider success converts reservation to exactly one debit", () => {
  const unknown = applyProviderEvent(base, { id: "evt-unknown", status: "UNKNOWN" });
  const success = applyProviderEvent(unknown.transaction, { id: "evt-success", status: "SUCCESS" });
  if (success.transaction.status !== "SUCCEEDED" || !success.transaction.debitApplied ||
      success.transaction.reservedAmount !== 0) throw new Error("reservation was not converted to one debit");
});
Deno.test("definitive failure releases a reservation without a debit", () => {
  const failed = applyProviderEvent(base, { id: "evt-failed", status: "FAILED" });
  if (failed.transaction.status !== "FAILED" || failed.transaction.debitApplied ||
      failed.transaction.reservedAmount !== 0) throw new Error("failed purchase retained or debited funds");
});
Deno.test("wallet balance invariant prevents negative or over-reserved accounts", () => {
  assertWalletBalanceInvariant(100, 100);
  for (const [ledger, reserved] of [[-1, 0], [100, -1], [100, 101], [1.5, 0]]) {
    let rejected = false;
    try { assertWalletBalanceInvariant(ledger, reserved); } catch { rejected = true; }
    if (!rejected) throw new Error("invalid wallet balance accepted");
  }
});
