import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import {
  ALL_PLUGIN_TOOLS,
  getGeminiFunctionDeclarations,
  getToolAccessNotice,
  selectToolsForTurn,
  GITHUB_CHANGE_BUNDLE_ROUTING_RULES,
  approvalActionTypeForTool,
  canOfferWriteTools,
  getToolReauthorizationStatuses,
  appendToolReauthorizationStatus,
} from "./registry.ts";
import type { ToolProviderAccessMap } from "./types.ts";
import { approvalResourceKey } from "../approval_key.ts";

const github: NonNullable<ToolProviderAccessMap["github"]> = {
  connected: true,
  enabled: true,
  accountOwned: true,
  scopes: ["repo", "read:user", "workflow"],
  requiredScopes: [],
  allowMutations: true,
};

Deno.test("catalog metadata is centralized and declarations mirror it", () => {
  assertEquals(ALL_PLUGIN_TOOLS.length, 42);
  assertEquals(ALL_PLUGIN_TOOLS.some((tool) => tool.name === "web_search" && tool.riskLevel === "read"), true);
  assertEquals(ALL_PLUGIN_TOOLS.some((tool) => tool.name === "google_calendar_delete_event" && tool.riskLevel === "dispatch"), true);
  assertEquals(ALL_PLUGIN_TOOLS.some((tool) => tool.name === "google_gmail_send_message" && tool.riskLevel === "dispatch"), true);
  assertEquals(ALL_PLUGIN_TOOLS.some((tool) => tool.name === "google_drive_organize_file" && tool.riskLevel === "write"), true);
  for (const tool of ALL_PLUGIN_TOOLS) {
    assertEquals(typeof tool.capability, "string");
    assertEquals(Array.isArray(tool.oauthScopes), true);
    assertEquals(typeof tool.streaming, "boolean");
    assertEquals(typeof tool.cancellation, "string");
    assertEquals(["read", "write", "dispatch"].includes(tool.riskLevel), true);
    assertEquals(typeof tool.executor, "string");
    assertEquals(typeof tool.retryPolicy.maxRetries, "number");
  }
  assertEquals(getGeminiFunctionDeclarations("github").length, 16);
  assertEquals(getGeminiFunctionDeclarations().some((tool) => tool.name === "github_submit_pr_bundle"), false);
});

Deno.test("authorized tools are independent of current and previous prompt text", () => {
  const first = selectToolsForTurn("selamat pagi", {
    providerAccess: { github },
    allowWriteTools: false,
  }).map((tool) => tool.name);
  const second = selectToolsForTurn("cek gmail dan kalender", {
    providerAccess: { github },
    allowWriteTools: false,
  }).map((tool) => tool.name);
  assertEquals(first, second);
  assertEquals(first.includes("github_read_file"), true);
  assertEquals(first.includes("github_submit_pr_bundle"), false);
  assertEquals(first.includes("github_create_pr"), false);
});

Deno.test("tool-level OAuth scope checks keep only tools with actual grants", () => {
  const tools = selectToolsForTurn("apapun", {
    providerAccess: { github: { ...github, scopes: ["repo", "read:user"] } },
    allowWriteTools: true,
  });
  assertEquals(tools.some((tool) => tool.name === "github_read_file"), true);
  assertEquals(tools.some((tool) => tool.name === "github_trigger_workflow"), false);
});

Deno.test("provider registry state, connection ownership, and write flag fail closed", () => {
  const base = { ...github };
  for (const patch of [
    { enabled: false },
    { connected: false },
    { accountOwned: false },
  ]) {
    assertEquals(selectToolsForTurn("unrelated", {
      providerAccess: { github: { ...base, ...patch } },
      allowWriteTools: true,
    }).length, 0);
  }
  const readOnly = selectToolsForTurn("unrelated", {
    providerAccess: { github },
    allowWriteTools: false,
  });
  assertEquals(readOnly.every((tool) => tool.name.startsWith("github_") &&
    !["github_create_branch", "github_create_or_update_file", "github_create_pr",
      "github_trigger_workflow", "github_submit_pr_bundle"].includes(tool.name)), true);
});

Deno.test("access notice tells connected users exactly which scopes must be reauthorized", () => {
  const notice = getToolAccessNotice({
    github: { ...github, scopes: ["read:user"] },
  });
  assertStringIncludes(notice, "akun terhubung");
  assertStringIncludes(notice, "repo");
  assertStringIncludes(notice, "workflow");
  assertStringIncludes(notice, "menghubungkan ulang");
});

Deno.test("read diagnostics and follow-up writes are selected by server policy, not prompt wording", () => {
  const access: ToolProviderAccessMap = { github };
  const allowWriteTools = canOfferWriteTools(access);
  assertEquals(canOfferWriteTools({ github: { ...github, scopes: [] } }), false);
  const read = selectToolsForTurn("cek project saya dan cari penyebab error", { providerAccess: access, allowWriteTools });
  const followUp = selectToolsForTurn("sekarang perbaiki", { providerAccess: access, allowWriteTools });
  assertEquals(read.some((tool) => tool.name === "github_read_file"), true);
  assertEquals(followUp.some((tool) => tool.name === "github_create_or_update_file"), true);
});
Deno.test("Gmail catalog accepts the same read-scope aliases as google-executor", () => {
  for (const scope of ["https://www.googleapis.com/auth/gmail.readonly","https://www.googleapis.com/auth/gmail.modify","https://mail.google.com/"]) {
    const tools = selectToolsForTurn("halo", { providerAccess: { google_gmail: {
      connected: true, enabled: true, accountOwned: true, scopes: [scope], requiredScopes: [], allowMutations: false,
    } }, allowWriteTools: false });
    assertEquals(tools.some((tool) => tool.name === "google_gmail_list_messages"), true);
    assertEquals(tools.some((tool) => tool.name === "google_gmail_get_message"), true);
  }
});
Deno.test("scope shortages produce structured reauthorization status", () => {
  const statuses = getToolReauthorizationStatuses({ google_gmail: {
    connected: true, enabled: true, accountOwned: true, scopes: ["openid","email"], requiredScopes: [], allowMutations: false,
  } });
  assertEquals(statuses.length, 1);
  assertEquals(statuses[0].provider, "google_gmail");
  assertEquals(statuses[0].missing_scopes.includes("https://www.googleapis.com/auth/gmail.readonly"), true);
  assertEquals(statuses[0].reauthorization_required, true);
});

Deno.test("runtime executor scope errors merge into additive provider reauthorization status", () => {
  const statuses: Array<{provider: "google_gmail" | "supabase"; missing_scopes: string[]; reauthorization_required: true}> = [];
  assertEquals(appendToolReauthorizationStatus(statuses, {
    provider: "supabase", missing_scopes: ["database:read"], reauthorization_required: true,
  }), true);
  assertEquals(appendToolReauthorizationStatus(statuses, {
    provider: "supabase", missing_scopes: ["database:read", "database:read"], reauthorization_required: true,
  }), true);
  assertEquals(statuses.length, 1);
  assertEquals(statuses[0].missing_scopes, ["database:read"]);
  assertEquals(appendToolReauthorizationStatus(statuses, { provider: "unknown", missing_scopes: ["x"], reauthorization_required: true }), false);
});

Deno.test("GitHub file mutation schema requires branch", () => {
  const tool = ALL_PLUGIN_TOOLS.find((item) => item.name === "github_create_or_update_file")!;
  assertEquals((tool.parameters.required as string[]).includes("branch"), true);
});

Deno.test("GitHub read catalog exposes code search, batch read, compare, and workflow inspection as risk A",()=>{
  const names=["github_code_search","github_read_many_files","github_compare_refs","github_list_workflows","github_list_workflow_runs","github_read_workflow_jobs"];
  for(const name of names){
    const tool=ALL_PLUGIN_TOOLS.find(x=>x.name===name);
    assertEquals(Boolean(tool),true);
    assertEquals(tool?.riskLevel,"read");
    assertEquals(tool?.provider,"github");
    assertEquals(tool?.executor,"github-executor");
  }
});

Deno.test("workflow logs, file verification, targeted patch, and Supabase connector tools are catalogued", () => {
  const expected: Array<[string, string, string]> = [
    ["github_read_workflow_logs", "read", "github-executor"],
    ["github_verify_file", "read", "github-executor"],
    ["github_apply_file_patch", "write", "github-executor"],
    ["supabase_inspect_schema", "read", "supabase-user-connector"],
    ["supabase_prepare_write", "write", "supabase-user-connector"],
    ["supabase_execute_write", "dispatch", "supabase-user-connector"],
    ["supabase_write_grant", "dispatch", "supabase-user-connector"],
  ];
  for (const [name, risk, executor] of expected) {
    const tool = ALL_PLUGIN_TOOLS.find((item) => item.name === name);
    assertEquals(Boolean(tool), true, name);
    assertEquals(tool?.riskLevel, risk, name);
    assertEquals(tool?.executor, executor, name);
  }
});


Deno.test("combined GitHub file change + PR routes to one visible bundle and one submit_pr_bundle approval", async () => {
  const declarations = getGeminiFunctionDeclarations("github");
  const bundle = declarations.filter((tool) => tool.name === "github_submit_pr_bundle");
  assertEquals(bundle.length, 1);
  assertEquals(approvalActionTypeForTool("github_submit_pr_bundle"), "submit_pr_bundle");
  assertEquals(approvalActionTypeForTool("github_create_branch"), "create_branch");
  assertEquals(approvalActionTypeForTool("github_create_or_update_file"), "create_or_update_file");
  assertEquals(approvalActionTypeForTool("github_create_pr"), "create_pr");
  assertStringIncludes(bundle[0].description, "exactly once");
  assertStringIncludes(bundle[0].description, "ONE approval action_type submit_pr_bundle");

  const selected = selectToolsForTurn("buat fitur lalu buat PR", {
    providerAccess: { github },
    allowWriteTools: true,
  });
  assertEquals(selected.some((tool) => tool.name === "github_submit_pr_bundle"), true);
  assertStringIncludes(GITHUB_CHANGE_BUNDLE_ROUTING_RULES, "WAJIB panggil github_submit_pr_bundle tepat SATU KALI");
  assertStringIncludes(GITHUB_CHANGE_BUNDLE_ROUTING_RULES, "hanya boleh dipakai jika pengguna secara eksplisit");
  assertStringIncludes(
    ALL_PLUGIN_TOOLS.find((tool) => tool.name === "github_create_branch")!.description,
    "ONLY when the user explicitly asks",
  );
  assertStringIncludes(
    ALL_PLUGIN_TOOLS.find((tool) => tool.name === "github_create_or_update_file")!.description,
    "WITHOUT opening a Pull Request",
  );
  assertStringIncludes(
    ALL_PLUGIN_TOOLS.find((tool) => tool.name === "github_create_pr")!.description,
    "already-existing branch",
  );

  const args = {
    repo: "gacoan449/Desapay",
    base: "main",
    head: "ai/add-feature",
    title: "feat: add feature",
    files: [{ path: "README.md", content: "feature" }],
  };
  const bundleApprovalKey = await approvalResourceKey("github_submit_pr_bundle", args);
  const persistedApprovalKey = await approvalResourceKey("submit_pr_bundle", args);
  assertEquals(bundleApprovalKey, persistedApprovalKey);
  assertEquals(bundleApprovalKey.length > 0, true);
});
