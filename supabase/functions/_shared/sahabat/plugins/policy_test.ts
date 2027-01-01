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

import { classifyAgentAction, isConservativeReadOnlySql, requiresAgentApproval, resolvePersistedExternalDataTaint, resolveTrustedAutonomyMode } from "./policy.ts";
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
  assertEquals(classifyAgentAction("supabase_execute_sql", { query: "update public.items set title = 'x' where id = 1" }), "C");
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

Deno.test("SQL classifier rejects adversarial CTE DML, multiple statements, comments, and side effects", () => {
  const unsafe = [
    "WITH changed AS (UPDATE public.items SET title='x' RETURNING *) SELECT * FROM changed",
    "WITH added AS (INSERT INTO public.items(title) VALUES ('x') RETURNING *) SELECT * FROM added",
    "SELECT 1; UPDATE public.items SET title='x'",
    "SELECT 1 -- safe\n; UPDATE public.items SET title='x'",
    "/* lead */ SELECT 1; /* hidden */ DELETE FROM public.items",
    "EXECUTE 'DELETE FROM public.items'",
    "CALL public.do_work()",
    "DO $$ BEGIN UPDATE public.items SET title='x'; END $$",
    "SELECT nextval('seq')",
    "SELECT setval('seq', 2)",
    "SELECT set_config('role','postgres',false)",
    "SELECT pg_terminate_backend(1)",
    "SELECT dblink('x','select 1')",
    "SELECT dblink_exec('x','delete from items')",
    "SELECT lo_import('/tmp/x')",
    "SELECT * FROM items FOR UPDATE",
    "SELECT 1 /* unterminated",
    "SELECT $$unterminated",
  ];
  for (const sql of unsafe) {
    assertEquals(isConservativeReadOnlySql(sql), false, sql);
    assertEquals(classifyAgentAction("supabase_execute_sql", { query: sql }), "C", sql);
  }
  assertEquals(isConservativeReadOnlySql("/* lead */ SELECT id, title FROM public.items WHERE id = 1"), true);
  assertEquals(isConservativeReadOnlySql("WITH rows AS (SELECT id FROM public.items) SELECT * FROM rows"), true);
  assertEquals(isConservativeReadOnlySql("SELECT 'UPDATE; DELETE' AS note, $$DROP TABLE$$ AS literal"), true);
});

Deno.test("persisted external reads taint resumed runs and failed history reads fail closed", () => {
  const mutating = new Set(["github_create_or_update_file", "github_create_branch"]);
  assertEquals(resolvePersistedExternalDataTaint([{ tool_name: "github_read_file", status: "done" }], false, mutating), true);
  assertEquals(resolvePersistedExternalDataTaint([{ tool_name: "github_create_branch", status: "done" }], false, mutating), false);
  assertEquals(resolvePersistedExternalDataTaint([], false, mutating), false);
  assertEquals(resolvePersistedExternalDataTaint(null, true, mutating), true);
  assertEquals(requiresAgentApproval({ riskClass: "B", autonomyMode: "auto", externalDataTainted: true }), true);
});

Deno.test("SQL classifier allows known pure aggregates and rejects unknown function calls", () => {
  assertEquals(isConservativeReadOnlySql("SELECT count(*) FROM public.items"), true);
  assertEquals(isConservativeReadOnlySql("SELECT public.unknown_side_effect()"), false);
  assertEquals(classifyAgentAction("supabase_execute_sql", { query: "SELECT public.unknown_side_effect()" }), "C");
});

Deno.test("SQL classifier does not hide quoted function identifiers", () => {
  assertEquals(isConservativeReadOnlySql('SELECT "pg_terminate_backend"(1)'), false);
});

Deno.test("registered supabase_read_sql tool uses the conservative SQL classifier", () => {
  assertEquals(classifyAgentAction("supabase_read_sql", { query: "SELECT id FROM public.items" }), "A");
  assertEquals(classifyAgentAction("supabase_read_sql", { query: "WITH x AS (UPDATE public.items SET title='x' RETURNING *) SELECT * FROM x" }), "C");
  assertEquals(classifyAgentAction("supabase_read_sql", { query: "SELECT 1; DELETE FROM public.items" }), "C");
});

Deno.test("SQL classifier keeps multi-column SELECT in read-only class A", () => {
  const sql = "SELECT id, name, created_at FROM public.items LIMIT 10";
  assertEquals(isConservativeReadOnlySql(sql), true);
  assertEquals(classifyAgentAction("supabase_read_sql", { query: sql }), "A");
});

Deno.test("SQL classifier ignores mutation keywords inside string literals", () => {
  const sql = "SELECT 'UPDATE foo SET bar = 1; DELETE FROM x; DROP TABLE y' AS note FROM public.items";
  assertEquals(isConservativeReadOnlySql(sql), true);
  assertEquals(classifyAgentAction("supabase_read_sql", { query: sql }), "A");
});

Deno.test("SQL classifier keeps a pure read-only CTE in read-only class A", () => {
  const sql = "WITH active AS (SELECT id, name FROM public.items) SELECT id, name FROM active";
  assertEquals(isConservativeReadOnlySql(sql), true);
  assertEquals(classifyAgentAction("supabase_read_sql", { query: sql }), "A");
});

Deno.test("workflow dispatch is risk C and targeted file patch is risk B", () => {
  assertEquals(classifyAgentAction("github_trigger_workflow", { workflow: "deploy.yml", ref: "feature/test" }), "C");
  assertEquals(classifyAgentAction("github_apply_file_patch", { branch: "feature/test" }), "B");
  assertEquals(classifyAgentAction("github_apply_file_patch", { branch: "main" }), "C");
  assertEquals(requiresAgentApproval({ riskClass: "C", autonomyMode: "auto", externalDataTainted: false }), true);
});

Deno.test("Supabase schema inspection is a read-only class A action", () => {
  assertEquals(classifyAgentAction("supabase_inspect_schema", { schema: "public" }), "A");
  assertEquals(classifyAgentAction("supabase_prepare_write", { query: "update public.items set title='x' where id=1" }), "B");
  assertEquals(classifyAgentAction("supabase_execute_write", { approval_id: "pending-1" }), "C");
  assertEquals(classifyAgentAction("supabase_write_grant", { enabled: true }), "C");
});

Deno.test("Google Workspace send, reply, and every delete are always class C", () => {
  for (const name of ["google_gmail_send", "google_gmail_reply", "google_calendar_delete_event", "google_drive_delete_file"]) {
    assertEquals(classifyAgentAction(name, {}), "C", name);
    assertEquals(requiresAgentApproval({ riskClass: classifyAgentAction(name, {}), autonomyMode: "auto", externalDataTainted: false }), true, name);
  }
});
