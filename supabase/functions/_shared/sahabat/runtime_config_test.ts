import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { defaultSahabatRuntimeSnapshot } from "./config_cache.ts";
import { isPluginAutoAttachAllowed, isProviderMutationAllowed, resolveRuntimeSettings, trimHistoryToTokenBudget } from "./runtime_config.ts";

Deno.test("Control Plane settings are bounded and consumed", () => {
  const snapshot = defaultSahabatRuntimeSnapshot();
  snapshot.degraded = false;
  snapshot.control_plane = { context_strategy: "full_history", agent_max_steps: 99, context_max_messages: 12, context_max_tokens: 2048, sse_heartbeat_ms: 5000, allow_client_auto_approve: true, loop_repeat_threshold: 5, timeout_budgets: { tool_call_ms: 9000 }, retry_policy: { max_retries: 4 } };
  const cfg = resolveRuntimeSettings(snapshot);
  assertEquals(cfg.contextStrategy, "full_history");
  assertEquals(cfg.agentMaxSteps, 20);
  assertEquals(cfg.contextMaxMessages, 12);
  assertEquals(cfg.contextMaxTokens, 2048);
  assertEquals(cfg.sseHeartbeatMs, 5000);
  assertEquals(cfg.allowClientAutoApprove, true);
  assertEquals(cfg.loopRepeatThreshold, 5);
  assertEquals(cfg.timeoutBudgets.toolCallMs, 9000);
  assertEquals(cfg.retryPolicy.maxRetries, 4);
});

Deno.test("token budget keeps newest complete messages", () => {
  const history = [{ content: "a".repeat(40) }, { content: "b".repeat(40) }, { content: "c".repeat(40) }];
  assertEquals(trimHistoryToTokenBudget(history, 15).map((item) => item.content[0]), ["c"]);
});

Deno.test("provider mutation requires enabled plugin and server policy", () => {
  const snapshot = defaultSahabatRuntimeSnapshot();
  snapshot.degraded = false;
  snapshot.control_plane.allow_mutations = true;
  snapshot.plugins = [{ provider: "github", enabled: true, allow_mutations: true }];
  assertEquals(isProviderMutationAllowed(snapshot, "github"), true);
  snapshot.plugins[0].allow_mutations = false;
  assertEquals(isProviderMutationAllowed(snapshot, "github"), false);
});

Deno.test("nullable database fields preserve safe runtime defaults", () => {
  const snapshot = defaultSahabatRuntimeSnapshot();
  snapshot.control_plane = { agent_max_steps: null, context_max_messages: null, context_max_tokens: null, loop_repeat_threshold: null, sse_heartbeat_ms: null };
  const cfg = resolveRuntimeSettings(snapshot);
  assertEquals(cfg.agentMaxSteps, 8);
  assertEquals(cfg.contextMaxMessages, 6);
  assertEquals(cfg.contextMaxTokens, 8192);
  assertEquals(cfg.loopRepeatThreshold, 3);
  assertEquals(cfg.sseHeartbeatMs, 15_000);
});

Deno.test("degraded snapshot disables auto approval, mutations and plugin auto attach", () => {
  const snapshot = defaultSahabatRuntimeSnapshot();
  snapshot.control_plane.allow_client_auto_approve = true;
  snapshot.control_plane.allow_mutations = true;
  snapshot.plugins = [{ provider: "github", enabled: true, allow_mutations: true, auto_attach_mode: "always_when_connected" }];
  const cfg = resolveRuntimeSettings(snapshot);
  assertEquals(cfg.allowClientAutoApprove, false);
  assertEquals(cfg.allowMutations, false);
  assertEquals(cfg.autoAttachMode, "explicit_only");
  assertEquals(isProviderMutationAllowed(snapshot, "github"), false);
});

Deno.test("global mutation kill switch overrides provider allow_mutations", () => {
  const snapshot = defaultSahabatRuntimeSnapshot();
  snapshot.degraded = false;
  snapshot.control_plane.allow_mutations = false;
  snapshot.plugins = [{ provider: "github", enabled: true, allow_mutations: true }];
  assertEquals(isProviderMutationAllowed(snapshot, "github"), false);
});

Deno.test("plugin auto attach modes distinguish always, history and explicit request", () => {
  const snapshot = defaultSahabatRuntimeSnapshot();
  snapshot.degraded = false;
  snapshot.plugins = [{ provider: "github", enabled: true, auto_attach_mode: "intent_or_history" }];
  assertEquals(isPluginAutoAttachAllowed(snapshot, "github", "intent_or_history", false, false), false);
  assertEquals(isPluginAutoAttachAllowed(snapshot, "github", "intent_or_history", true, false), true);
  snapshot.plugins[0].auto_attach_mode = "explicit_only";
  assertEquals(isPluginAutoAttachAllowed(snapshot, "github", "intent_or_history", true, false), false);
  assertEquals(isPluginAutoAttachAllowed(snapshot, "github", "intent_or_history", false, true), true);
  snapshot.plugins[0].auto_attach_mode = "always_when_connected";
  assertEquals(isPluginAutoAttachAllowed(snapshot, "github", "intent_or_history", false, false), true);
});

Deno.test("effective context limit is minimum of control plane, chat config, and hard cap", () => {
  const snapshot = {
    control_plane: { context_max_messages: 16 },
    chat_config: { max_context_messages: 12 },
    models: [], health: [], plugins: [], loadedAt: Date.now(), degraded: false,
  };
  assertEquals(resolveRuntimeSettings(snapshot).contextMaxMessages, 12);
});

Deno.test("capability routing skips Gemma when tools or vision are required", async () => {
  const { filterModelCandidates } = await import("./runtime_config.ts");
  const models = [
    { model_id: "gemma-4-26b-a4b-it", supports_tools: false, supports_vision: false },
    { model_id: "gemini-3.1-flash-lite", supports_tools: true, supports_vision: true },
  ];
  assertEquals(filterModelCandidates(["gemma-4-26b-a4b-it", "gemini-3.1-flash-lite"], models, { tools: true }), ["gemini-3.1-flash-lite"]);
  assertEquals(filterModelCandidates(["gemma-4-26b-a4b-it", "gemini-3.1-flash-lite"], models, { vision: true }), ["gemini-3.1-flash-lite"]);
});
