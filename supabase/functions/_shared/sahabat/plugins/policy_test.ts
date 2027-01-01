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

import { classifyAgentAction, requiresAgentApproval, resolveTrustedAutonomyMode } from "./policy.ts";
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

Deno.test("Supabase SQL classifies read, ordinary writes, and dangerous DDL separately", () => {
  assertEquals(classifyAgentAction("supabase_execute_sql", { query: "select * from public.items" }), "A");
  assertEquals(classifyAgentAction("supabase_execute_sql", { query: "update public.items set title = 'x' where id = 1" }), "B");
  assertEquals(classifyAgentAction("supabase_execute_sql", { query: "drop table public.items" }), "C");
});

Deno.test("protected branch and production flags always classify as class C", () => {
  assertEquals(classifyAgentAction("github_create_or_update_file", { branch: "main" }), "C");
  assertEquals(classifyAgentAction("supabase_update_row", { production: true }), "C");
});

Deno.test("auto autonomy requires both server permission and trusted user", () => {
  assertEquals(resolveTrustedAutonomyMode("auto", true, true), "auto");
  assertEquals(resolveTrustedAutonomyMode("auto", true, false), "ask");
  assertEquals(resolveTrustedAutonomyMode("auto", false, true), "ask");
});
