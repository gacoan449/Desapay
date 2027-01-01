import { assertEquals } from "jsr:@std/assert@1";
import { ensureAgentRunForToolCall, resolveCodingMode, resolveServerAutonomyMode } from "./policy.ts";
Deno.test("halo does not enable coding context, extra iterations, or eager agent run", async () => {
  const turn = { prompt: "halo", mode: "santai", activeRepo: "" };
  const codingMode = resolveCodingMode(turn.mode, turn.activeRepo);
  const baseContext = 6, baseIterations = 8;
  const maxContext = codingMode ? Math.min(16, Math.max(baseContext, 12)) : Math.min(baseContext, 6);
  const maxIterations = codingMode ? Math.max(baseIterations, 10) : baseIterations;
  let createCalls = 0;
  const createRun = async () => { createCalls++; return "run-1"; };
  assertEquals(codingMode, false);
  assertEquals(maxContext, 6);
  assertEquals(maxIterations, 8);
  assertEquals(await ensureAgentRunForToolCall("read", "", createRun), "");
  assertEquals(createCalls, 0);
  assertEquals(await ensureAgentRunForToolCall("write", "", createRun), "run-1");
  assertEquals(createCalls, 1);
  assertEquals(resolveCodingMode("coding", ""), true);
  assertEquals(resolveCodingMode("santai", "owner/repo"), true);
});
Deno.test("client autonomy cannot bypass server approval", () => {
  assertEquals(resolveServerAutonomyMode("auto", false), "ask");
});
