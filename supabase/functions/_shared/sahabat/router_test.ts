import { assertEquals } from "jsr:@std/assert@1";
import { isModelHealthy, resolveReasoningConfig } from "./router.ts";
Deno.test("provider health circuit breaker excludes open model until cooldown", () => {
  const now = Date.parse("2027-01-01T00:00:00Z");
  const rows = [{ model_id: "model-a", circuit_state: "open", cooldown_until: "2027-01-01T00:01:00Z" }, { model_id: "model-b", circuit_state: "closed" }];
  assertEquals(isModelHealthy("model-a", rows, now), false);
  assertEquals(isModelHealthy("model-a", rows, now + 61_000), true);
  assertEquals(isModelHealthy("model-b", rows, now), true);
});
Deno.test("registry reasoning mode overrides model-name heuristics", () => {
  assertEquals(resolveReasoningConfig("custom-gemini-model", "high", "none"), { mode: "none" });
  assertEquals(resolveReasoningConfig("custom-gemini-model", "low", "thinking_budget"), { mode: "thinking_budget", thinkingBudget: 1024 });
});
