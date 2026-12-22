export type ProviderTransactionStatus =
  | "CREATED" | "RESERVED" | "SUBMITTING" | "PENDING_PROVIDER" | "UNKNOWN"
  | "SUCCEEDED" | "FAILED" | "REVERSED" | "MANUAL_REVIEW";

export type ProviderEventStatus = "SUCCESS" | "FAILED" | "PENDING" | "UNKNOWN";

export type ProviderTransaction = {
  idempotencyKey: string;
  requestHash: string;
  status: ProviderTransactionStatus;
  reservedAmount: number;
  debitApplied: boolean;
  reversalApplied: boolean;
  providerReference?: string;
  lastProviderEventId?: string;
};

export type TransitionResult = { transaction: ProviderTransaction; changed: boolean; reason: string };

const TERMINAL = new Set<ProviderTransactionStatus>(["SUCCEEDED", "FAILED", "REVERSED"]);
const SAFE_INTEGER = (n: number) => Number.isSafeInteger(n) && n >= 0;

export function assertSameIdempotentRequest(
  existing: Pick<ProviderTransaction, "idempotencyKey" | "requestHash">,
  key: string,
  requestHash: string,
): void {
  if (!key || existing.idempotencyKey !== key) throw new Error("idempotency_key_mismatch");
  if (existing.requestHash !== requestHash) throw new Error("idempotency_payload_conflict");
}

export function applyProviderEvent(
  current: ProviderTransaction,
  event: { id: string; status: ProviderEventStatus; providerReference?: string },
): TransitionResult {
  if (!event.id) throw new Error("provider_event_id_required");
  if (current.lastProviderEventId === event.id) return { transaction: current, changed: false, reason: "duplicate_event" };
  if (TERMINAL.has(current.status)) return { transaction: current, changed: false, reason: "terminal_state" };
  if (!["SUBMITTING", "PENDING_PROVIDER", "UNKNOWN", "MANUAL_REVIEW"].includes(current.status)) {
    throw new Error("provider_event_before_submission");
  }
  if (event.status === "UNKNOWN" || event.status === "PENDING") {
    return { transaction: { ...current, status: event.status === "UNKNOWN" ? "UNKNOWN" : "PENDING_PROVIDER", lastProviderEventId: event.id }, changed: true, reason: "non_terminal_provider_state" };
  }
  if (event.status === "SUCCESS") {
    return { transaction: { ...current, status: "SUCCEEDED", reservedAmount: 0, debitApplied: true, providerReference: event.providerReference, lastProviderEventId: event.id }, changed: true, reason: "provider_success" };
  }
  // A provider failure is not itself permission to reverse money. Reversal is a separate, ledger-backed action.
  return { transaction: { ...current, status: current.debitApplied ? "MANUAL_REVIEW" : "FAILED", reservedAmount: current.debitApplied ? current.reservedAmount : 0, providerReference: event.providerReference, lastProviderEventId: event.id }, changed: true, reason: current.debitApplied ? "failure_requires_ledger_reversal" : "provider_failure_without_debit" };
}

export function assertReservationInvariant(tx: ProviderTransaction): void {
  if (!tx.idempotencyKey || !tx.requestHash) throw new Error("idempotency_metadata_required");
  if (!SAFE_INTEGER(tx.reservedAmount)) throw new Error("invalid_reserved_amount");
  if (tx.reversalApplied && !tx.debitApplied) throw new Error("reversal_without_debit");
  if (tx.status === "UNKNOWN" && tx.reservedAmount <= 0 && !tx.debitApplied) {
    throw new Error("unknown_provider_result_must_hold_funds");
  }
  if (tx.status === "REVERSED" && !tx.reversalApplied) throw new Error("reversed_state_without_ledger_reversal");
}

export function assertWalletBalanceInvariant(ledgerBalance: number, reservedBalance: number): void {
  if (!Number.isSafeInteger(ledgerBalance) || !Number.isSafeInteger(reservedBalance) ||
      ledgerBalance < 0 || reservedBalance < 0 || reservedBalance > ledgerBalance) {
    throw new Error("wallet_balance_invariant_violation");
  }
}
