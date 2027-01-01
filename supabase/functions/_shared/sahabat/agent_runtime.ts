/**
 * Deterministic agent-runtime primitives shared by Sahabat server endpoints.
 * Tool outputs are untrusted data. Authorization remains in the executor/policy layer.
 */
export type RuntimeToolCall = {
  id?: string;
  name: string;
  args: Record<string, unknown>;
  risk: "read" | "write" | "dispatch";
  retry?: { maxRetries: number; retryOn: string[] };
};
export type RuntimeToolResult = {
  ok: boolean;
  code?: string;
  retryable?: boolean;
  externalData?: boolean;
  truncated?: boolean;
  totalChars?: number;
  totalLines?: number;
  offset?: number;
  nextOffset?: number | null;
  [key: string]: unknown;
};
export type RuntimeStep = {
  tool_name: string;
  status: "running" | "done" | "error" | "skipped" | "awaiting_approval";
  idempotency_key?: string;
  result?: RuntimeToolResult;
};
export type RuntimeBudget = {
  maxSteps: number;
  maxTokens: number;
  usedTokens: number;
  startedAt: number;
  loopTimeoutMs: number;
  toolTimeoutMs: number;
};
export type RuntimeHooks = {
  execute: (call: RuntimeToolCall, signal: AbortSignal) => Promise<RuntimeToolResult>;
  persistStep: (call: RuntimeToolCall, status: RuntimeStep["status"], result?: RuntimeToolResult) => Promise<void>;
  persistTaint: () => Promise<void>;
  signal?: AbortSignal;
  now?: () => number;
  concurrency?: number;
  repeatThreshold?: number;
};
export type RuntimeBatchResult = {
  results: Array<{ call: RuntimeToolCall; result: RuntimeToolResult; skipped?: boolean }>;
  externalDataTainted: boolean;
  checkpoint: boolean;
  reason?: "cancelled" | "step_budget" | "token_budget" | "loop_timeout" | "repeat_threshold" | "taint_persist_failed";
};
const stable = (v: unknown): string => {
  if (Array.isArray(v)) return "[" + v.map(stable).join(",") + "]";
  if (v && typeof v === "object") {
    const o = v as Record<string, unknown>;
    return "{" + Object.keys(o).sort().filter(k => o[k] !== undefined)
      .map(k => JSON.stringify(k) + ":" + stable(o[k])).join(",") + "}";
  }
  return JSON.stringify(v ?? null);
};
export function runtimeIdempotencyKey(call: RuntimeToolCall): string {
  return call.name + ":" + stable(call.args);
}
export async function loadPagedRows<T>(
  fetchPage: (from: number, to: number) => Promise<{ data: T[] | null; error?: unknown }>,
  pageSize = 500,
  maxPages = 100,
): Promise<{ rows: T[]; complete: boolean }> {
  const rows: T[] = [];
  const size = Math.max(1, Math.min(1000, Math.floor(pageSize)));
  const pages = Math.max(1, Math.min(100, Math.floor(maxPages)));
  try {
    for (let page = 0; page < pages; page++) {
      const result = await fetchPage(page * size, (page + 1) * size - 1);
      if (result.error || !Array.isArray(result.data)) return { rows, complete: false };
      rows.push(...result.data);
      if (result.data.length < size) return { rows, complete: true };
    }
  } catch { return { rows, complete: false }; }
  return { rows, complete: false };
}
export async function persistExternalDataTaintStep(
  runId: string, stepIndex: number,
  insert: (row: { run_id: string; step_index: number; tool_name: string; status: "done"; summary: string }) => Promise<boolean>,
): Promise<boolean> {
  if (!runId || !Number.isInteger(stepIndex) || stepIndex < 0) return false;
  try {
    return await insert({ run_id: runId, step_index: stepIndex, tool_name: "external_data_taint",
      status: "done", summary: "External/untrusted read data consumed; run remains tainted." });
  } catch { return false; }
}
export function isRetryableRuntimeFailure(result: RuntimeToolResult, retryOn: readonly string[]): boolean {
  return result.retryable === true && typeof result.code === "string" &&
    retryOn.includes(result.code) && !/^(400|401|403|404|422)$/.test(result.code);
}
export async function executeWithRuntimeRetry(
  call: RuntimeToolCall,
  execute: RuntimeHooks["execute"],
  signal: AbortSignal,
): Promise<RuntimeToolResult> {
  const policy = call.retry ?? { maxRetries: 0, retryOn: [] };
  const retries = Math.max(0, Math.min(3, Math.floor(policy.maxRetries)));
  for (let attempt = 0; ; attempt++) {
    if (signal.aborted) return { ok: false, code: "cancelled", retryable: false };
    try {
      const result = await execute(call, signal);
      if (result.ok || attempt >= retries || !isRetryableRuntimeFailure(result, policy.retryOn)) return result;
    } catch (error) {
      const code = error instanceof Error ? error.message : "tool_error";
      const retryable = policy.retryOn.includes(code);
      if (attempt >= retries || !retryable || signal.aborted) {
        return { ok: false, code, retryable };
      }
    }
    const delay = Math.min(4000, 250 * (2 ** attempt));
    await new Promise<void>((resolve) => {
      const finish = () => { signal.removeEventListener("abort", onAbort); resolve(); };
      const timer = setTimeout(finish, delay);
      const onAbort = () => { clearTimeout(timer); finish(); };
      signal.addEventListener("abort", onAbort, { once: true });
    });
  }
}
export function isIncompleteRead(result: RuntimeToolResult | undefined): boolean {
  return result?.truncated === true || (typeof result?.nextOffset === "number" && result.nextOffset >= 0);
}
export function assertFullOverwriteAllowed(
  lastRead: RuntimeToolResult | undefined,
): { ok: true } | { ok: false; code: "file_read_incomplete"; message: string } {
  if (isIncompleteRead(lastRead)) return {
    ok: false,
    code: "file_read_incomplete",
    message: "Pembacaan file belum lengkap. Baca sisa rentang atau gunakan patch terarah sebelum overwrite penuh.",
  };
  return { ok: true };
}
export function shouldStopForRepeat(count: number, threshold: number): boolean {
  return count >= Math.max(1, Math.min(20, Math.floor(threshold)));
}
export function resumeCompletedKeys(steps: readonly RuntimeStep[]): Set<string> {
  return new Set(steps.filter(s => s.status === "done" && s.idempotency_key).map(s => s.idempotency_key!));
}
function budgetReason(budget: RuntimeBudget, now: number): RuntimeBatchResult["reason"] | undefined {
  if (budget.usedTokens >= budget.maxTokens) return "token_budget";
  if (now - budget.startedAt >= budget.loopTimeoutMs) return "loop_timeout";
  return undefined;
}
/**
 * Reads in a contiguous model turn are concurrent (bounded); writes/dispatches
 * are sequential. Persist taint before control can advance to a later mutation.
 */
export async function executeRuntimeBatch(
  calls: readonly RuntimeToolCall[],
  priorSteps: readonly RuntimeStep[],
  budget: RuntimeBudget,
  hooks: RuntimeHooks,
): Promise<RuntimeBatchResult> {
  const now = hooks.now ?? Date.now;
  const done = resumeCompletedKeys(priorSteps);
  const counts = new Map<string, number>();
  for (const call of calls) counts.set(runtimeIdempotencyKey(call), (counts.get(runtimeIdempotencyKey(call)) ?? 0) + 1);
  const threshold = Math.max(1, Math.min(20, Math.floor(hooks.repeatThreshold ?? 3)));
  const results: RuntimeBatchResult["results"] = [];
  let tainted = priorSteps.some(s => s.status === "done" && s.result?.externalData === true);
  let completedCount = priorSteps.filter(s => s.status === "done").length;
  const controller = new AbortController();
  const abort = () => controller.abort(hooks.signal?.reason ?? "cancelled");
  if (hooks.signal?.aborted) abort();
  else hooks.signal?.addEventListener("abort", abort, { once: true });
  const check = (): RuntimeBatchResult["reason"] | undefined => {
    if (controller.signal.aborted) return "cancelled";
    if (completedCount >= budget.maxSteps) return "step_budget";
    return budgetReason(budget, now());
  };
  const run = async (call: RuntimeToolCall) => {
    const key = runtimeIdempotencyKey(call);
    if (done.has(key)) {
      results.push({ call, result: { ok: true, cached: true }, skipped: true });
      return;
    }
    if (shouldStopForRepeat(counts.get(key) ?? 0, threshold)) {
      results.push({ call, result: { ok: false, code: "loop_repeat_threshold", retryable: false } });
      return;
    }
    const reason = check();
    if (reason) return;
    await hooks.persistStep(call, "running");
    const timeout = Math.max(1, Math.min(budget.toolTimeoutMs, budget.loopTimeoutMs - (now() - budget.startedAt)));
    const timeoutController = new AbortController();
    const onAbort = () => timeoutController.abort(controller.signal.reason);
    controller.signal.addEventListener("abort", onAbort, { once: true });
    const timer = setTimeout(() => timeoutController.abort("tool_timeout"), timeout);
    let result: RuntimeToolResult;
    try {
      result = await executeWithRuntimeRetry(call, hooks.execute, timeoutController.signal);
    } finally {
      clearTimeout(timer);
      controller.signal.removeEventListener("abort", onAbort);
    }
    await hooks.persistStep(call, result.ok ? "done" : "error", result);
    if (result.ok) completedCount++;
    if (result.externalData === true) tainted = true;
    results.push({ call, result });
  };
  try {
    let index = 0;
    while (index < calls.length) {
      const reason = check();
      if (reason) return { results, externalDataTainted: tainted, checkpoint: true, reason };
      if (calls[index].risk === "read") {
        const batch: RuntimeToolCall[] = [];
        while (index < calls.length && calls[index].risk === "read" && batch.length < Math.max(1, Math.min(4, hooks.concurrency ?? 3))) batch.push(calls[index++]);
        await Promise.all(batch.map(run));
      } else {
        const call = calls[index++];
        // The taint write must commit before any mutation is invoked.
        if (tainted) {
          try { await hooks.persistTaint(); }
          catch { return { results, externalDataTainted: true, checkpoint: true, reason: "taint_persist_failed" }; }
        }
        await run(call);
      }
      const stopped = check();
      if (stopped) return { results, externalDataTainted: tainted, checkpoint: true, reason: stopped };
    }
    return { results, externalDataTainted: tainted, checkpoint: false };
  } finally {
    hooks.signal?.removeEventListener("abort", abort);
  }
}

export function sliceFileContent(content: string, rawOffset = 0, rawLimit = 40_000) {
  const totalChars = content.length;
  const offset = Math.max(0, Math.min(totalChars, Number.isSafeInteger(rawOffset) ? rawOffset : 0));
  const limit = Math.max(1000, Math.min(40_000, Number.isSafeInteger(rawLimit) ? rawLimit : 40_000));
  const next = Math.min(totalChars, offset + limit);
  return {
    content: content.slice(offset, next),
    truncated: next < totalChars,
    total_chars: totalChars,
    total_lines: content.split("\n").length,
    offset,
    next_offset: next < totalChars ? next : null,
  };
}

export function hasCompleteFileReadCoverage(
  ranges: readonly { offset: unknown; total_chars: unknown; next_offset: unknown }[],
): boolean {
  if (!ranges.length) return false;
  const total = ranges.reduce((max, row) => Math.max(max, Number(row.total_chars) || 0), 0);
  if (total <= 0) return false;
  let covered = 0;
  for (const row of ranges) {
    const start = Math.max(0, Number(row.offset) || 0);
    const end = row.next_offset === null || row.next_offset === undefined
      ? Number(row.total_chars) : Math.max(start, Number(row.next_offset) || start);
    if (start <= covered) covered = Math.max(covered, end);
  }
  return covered >= total;
}
