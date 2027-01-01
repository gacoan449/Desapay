import type { LlmProvider, ProviderError, ProviderRequest, ProviderResponse } from "./types.ts";
import { isRetryableProviderError } from "./common.ts";

export interface RetryPolicy { maxRetries: number; baseDelayMs: number; maxDelayMs: number; jitterRatio: number; }
const abortError = () => Object.assign(new Error("request cancelled"), { kind: "cancelled", retryable: false });
function wait(ms: number, signal?: AbortSignal): Promise<void> {
  if (signal?.aborted) return Promise.reject(abortError());
  return new Promise((resolve, reject) => {
    const timer = setTimeout(done, ms);
    function done() { signal?.removeEventListener("abort", cancel); resolve(); }
    function cancel() { clearTimeout(timer); signal?.removeEventListener("abort", cancel); reject(abortError()); }
    signal?.addEventListener("abort", cancel, { once: true });
  });
}
export async function withProviderRetry<T>(operation: () => Promise<T>, policy: RetryPolicy, signal?: AbortSignal): Promise<T> {
  const max = Math.max(0, Math.min(5, Math.floor(policy.maxRetries)));
  for (let attempt = 0; ; attempt++) {
    if (signal?.aborted) throw abortError();
    try { return await operation(); } catch (unknownError) {
      const error = unknownError as Partial<ProviderError>;
      if (!isRetryableProviderError(unknownError) || attempt >= max || signal?.aborted) throw unknownError;
      const exponential = Math.min(policy.maxDelayMs, policy.baseDelayMs * 2 ** attempt);
      const jitter = exponential * Math.max(0, Math.min(1, policy.jitterRatio)) * Math.random();
      const delay = error.retryAfterMs !== undefined ? Math.min(300_000, Math.max(0, error.retryAfterMs)) : Math.min(policy.maxDelayMs, exponential + jitter);
      await wait(delay, signal);
    }
  }
}
export async function generateWithFallback(
  candidates: Array<{ provider: LlmProvider; request: ProviderRequest }>,
  policy: RetryPolicy,
  signal?: AbortSignal,
): Promise<ProviderResponse> {
  let lastError: unknown;
  for (const candidate of candidates) {
    if (signal?.aborted) throw abortError();
    try {
      return await withProviderRetry(() => candidate.provider.generate(candidate.request, signal), policy, signal);
    } catch (error) {
      lastError = error;
      const providerError = error as Partial<ProviderError>;
      // Authentication and malformed-request errors are configuration failures,
      // not availability failures. Never hide them behind a fallback model.
      if (!providerError.retryable) throw error;
    }
  }
  throw lastError ?? new Error("no_provider_candidate_available");
}

/**
 * Buffer text deltas per provider attempt and publish only the successful attempt.
 * A retry starts from an empty buffer, so partial output from a failed attempt
 * can never overlap the successful fallback/retry in the client stream.
 */
export async function withProviderStreamRetry<T>(
  operation: (onAttemptText: (delta: string) => void) => Promise<T>,
  onText: (delta: string) => void,
  policy: RetryPolicy,
  signal?: AbortSignal,
): Promise<T> {
  let committedDeltas: string[] = [];
  const result = await withProviderRetry(async () => {
    const attemptDeltas: string[] = [];
    const value = await operation((delta) => {
      if (delta) attemptDeltas.push(delta);
    });
    committedDeltas = attemptDeltas;
    return value;
  }, policy, signal);
  for (const delta of committedDeltas) onText(delta);
  return result;
}
