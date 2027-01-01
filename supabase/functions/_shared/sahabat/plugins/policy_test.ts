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

import { classifyAgentAction, requiresAgentApproval } from "./policy.ts";
Deno.test("server autonomy only enables auto when server policy allows it", () => {
  assertEquals(resolveServerAutonomyMode("auto", false), "ask");
  assertEquals(resolveServerAutonomyMode("auto", true), "auto");
});
Deno.test("risk class C always requires approval even in auto mode", () => {
  assertEquals(classifyAgentAction("github_workflow_dispatch", {}), "C");
  assertEquals(requiresAgentApproval({ riskClass: "C", autonomyMode: "auto", externalDataTainted: false }), true);
});
Deno.test("tainted external reads force approval for later class B writes", () => {
  assertEquals(classifyAgentAction("github_create_or_update_file", {}), "B");
  assertEquals(requiresAgentApproval({ riskClass: "B", autonomyMode: "auto", externalDataTainted: true }), true);
  assertEquals(requiresAgentApproval({ riskClass: "B", autonomyMode: "auto", externalDataTainted: false }), false);
  assertEquals(requiresAgentApproval({ riskClass: "B", autonomyMode: "ask", externalDataTainted: false }), true);
});
