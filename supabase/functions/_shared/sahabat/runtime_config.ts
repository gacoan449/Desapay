import type { SahabatRuntimeSnapshot } from "./config_cache.ts";

export interface RuntimeSettings {
  contextStrategy: "sliding_token_budget" | "rolling_summary" | "full_history";
  contextMaxMessages: number;
  contextMaxTokens: number;
  agentMaxSteps: number;
  loopRepeatThreshold: number;
  allowClientAutoApprove: boolean;
  allowMutations: boolean;
  sseHeartbeatMs: number;
  timeoutBudgets: { configMs: number; ttftMs: number; modelTotalMs: number; toolCallMs: number; loopTotalMs: number; imageMs: number };
  retryPolicy: { maxRetries: number; baseDelayMs: number; maxDelayMs: number; jitterRatio: number };
  autoAttachMode: "always_when_connected" | "intent_or_history" | "explicit_only";
}
const record = (v: unknown): Record<string, unknown> => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {};
function boundedInt(v: unknown, fallback: number, min: number, max: number): number {
  if (v === null || v === undefined || v === "") return fallback;
  const n = typeof v === "number" ? Math.floor(v) : Number(v);
  return Number.isFinite(n) ? Math.max(min, Math.min(max, n)) : fallback;
}
function boundedNumber(v: unknown, fallback: number, min: number, max: number): number {
  if (v === null || v === undefined || v === "") return fallback;
  const n = Number(v);
  return Number.isFinite(n) ? Math.max(min, Math.min(max, n)) : fallback;
}
export function resolveRuntimeSettings(snapshot: SahabatRuntimeSnapshot): RuntimeSettings {
  const cp = snapshot.control_plane;
  const timeout = record(cp.timeout_budgets);
  const retry = record(cp.retry_policy);
  const strategy = String(cp.context_strategy ?? "sliding_token_budget");
  const pluginModes = snapshot.plugins.map((row) => String(row.auto_attach_mode ?? "")).filter(Boolean);
  const attach = String(cp.auto_attach_mode ?? (pluginModes.includes("explicit_only") ? "explicit_only" : pluginModes.includes("always_when_connected") ? "always_when_connected" : "intent_or_history"));
  return {
    contextStrategy: ["sliding_token_budget", "rolling_summary", "full_history"].includes(strategy) ? strategy as RuntimeSettings["contextStrategy"] : "sliding_token_budget",
    contextMaxMessages: Math.min(
      boundedInt(cp.context_max_messages, 6, 1, 60),
      boundedInt(snapshot.chat_config.max_context_messages, boundedInt(cp.context_max_messages, 6, 1, 60), 1, 60),
      60,
    ),
    contextMaxTokens: boundedInt(cp.context_max_tokens, 8192, 512, 100_000),
    // Hard safety ceiling: the model cannot make an unbounded tool loop.
    agentMaxSteps: boundedInt(cp.agent_max_steps, 8, 1, 20),
    loopRepeatThreshold: boundedInt(cp.loop_repeat_threshold, 3, 2, 20),
    allowClientAutoApprove: !snapshot.degraded && cp.allow_client_auto_approve === true,
    allowMutations: !snapshot.degraded && cp.allow_mutations !== false,
    sseHeartbeatMs: boundedInt(cp.sse_heartbeat_ms, 15_000, 3_000, 60_000),
    timeoutBudgets: {
      configMs: boundedInt(timeout.config_ms, 5_000, 1_000, 30_000),
      ttftMs: boundedInt(timeout.ttft_ms, 25_000, 1_000, 120_000),
      modelTotalMs: boundedInt(timeout.model_total_ms, 45_000, 1_000, 180_000),
      toolCallMs: boundedInt(timeout.tool_call_ms, 25_000, 1_000, 120_000),
      loopTotalMs: boundedInt(timeout.loop_total_ms, 90_000, 1_000, 240_000),
      imageMs: boundedInt(timeout.image_ms, 45_000, 1_000, 180_000),
    },
    retryPolicy: {
      maxRetries: boundedInt(retry.max_retries, 2, 0, 5),
      baseDelayMs: boundedInt(retry.base_delay_ms, 400, 50, 10_000),
      maxDelayMs: boundedInt(retry.max_delay_ms, 4_000, 100, 30_000),
      jitterRatio: boundedNumber(retry.jitter_ratio, 0.25, 0, 1),
    },
    autoAttachMode: snapshot.degraded ? "explicit_only" : ["always_when_connected", "intent_or_history", "explicit_only"].includes(attach) ? attach as RuntimeSettings["autoAttachMode"] : "intent_or_history",
  };
}
export function trimHistoryToTokenBudget<T extends { content?: string; parts?: Array<{ text?: string }> }>(history: readonly T[], maxTokens: number, strategy: RuntimeSettings["contextStrategy"] = "sliding_token_budget"): T[] {
  const textOf = (item: T) => typeof item.content === "string" ? item.content : (item.parts ?? []).map((part) => part.text ?? "").join("");
  if (strategy === "full_history") {
    const total = history.reduce((sum, item) => sum + Math.max(1, Math.ceil(textOf(item).length / 4)), 0);
    if (total <= maxTokens) return [...history];
  }
  // rolling_summary intentionally uses the existing bounded sliding window in PR 2;
  // persistent summarization is deferred to PR 4.
  const output: T[] = [];
  let used = 0;
  for (let i = history.length - 1; i >= 0; i--) {
    const item = history[i];
    const cost = Math.max(1, Math.ceil(textOf(item).length / 4));
    if (used + cost > maxTokens && output.length > 0) break;
    if (cost > maxTokens) continue;
    output.unshift(item);
    used += cost;
  }
  return output;
}
export function isProviderMutationAllowed(snapshot: SahabatRuntimeSnapshot, provider: string): boolean {
  const row = snapshot.plugins.find((item) => String(item.provider ?? "") === provider);
  return !snapshot.degraded && !!row && row.enabled === true && row.allow_mutations === true && snapshot.control_plane.allow_mutations !== false;
}
export function isPluginAutoAttachAllowed(
  snapshot: SahabatRuntimeSnapshot,
  provider: string,
  fallbackMode: RuntimeSettings["autoAttachMode"],
  hasHistoryOrIntent = false,
  explicitlyRequested = false,
): boolean {
  if (snapshot.degraded) return false;
  const row = snapshot.plugins.find((item) => String(item.provider ?? "") === provider);
  if (!row || row.enabled !== true) return false;
  const mode = String(row.auto_attach_mode ?? fallbackMode);
  if (mode === "always_when_connected") return true;
  if (mode === "intent_or_history") return hasHistoryOrIntent || explicitlyRequested;
  return mode === "explicit_only" && explicitlyRequested;
}


/** Filter model candidates before selection; missing capability metadata fails closed when required. */
export function filterModelCandidates(
  candidates: readonly string[],
  registry: readonly Record<string, unknown>[],
  requirements: { tools?: boolean; vision?: boolean },
): string[] {
  if (!requirements.tools && !requirements.vision) return [...candidates];
  return candidates.filter((modelId) => {
    const row = registry.find((item) => item.model_id === modelId);
    if (!row) return false;
    if (requirements.tools && row.supports_tools !== true) return false;
    if (requirements.vision && row.supports_vision !== true) return false;
    return true;
  });
}
