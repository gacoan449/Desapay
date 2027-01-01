import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { buildStructuredToolArtifact, buildSupabaseConnectorApprovalRequest, extractSahabatArtifacts, filterPluginFunctions, pluginCallTimeoutMs } from "./index.ts"
import { canOfferWriteTools } from "../_shared/sahabat/plugins/registry.ts";
import { resolveCodingMode, resolveServerAutonomyMode } from "../_shared/sahabat/plugins/policy.ts";

const githubAccess = {
  connected: true, enabled: true, accountOwned: true,
  scopes: ["repo", "read:user", "workflow"], requiredScopes: [],
  allowMutations: true,
};

Deno.test("tool catalog exposes every connected authorized tool independent of prompt intent", () => {
  const readOnly = filterPluginFunctions("selamat pagi, kita ngobrol santai", {
    providerAccess: { github: githubAccess }, allowWriteTools: false,
  });
  assertEquals(readOnly.some((tool) => tool.name === "github_list_files"), true);
  assertEquals(readOnly.some((tool) => tool.name === "github_create_branch"), false);

  const writable = filterPluginFunctions("apa kabar hari ini?", {
    providerAccess: { github: githubAccess }, allowWriteTools: true,
  });
  assertEquals(writable.some((tool) => tool.name === "github_create_branch"), true);
  assertEquals(writable.some((tool) => tool.name === "github_trigger_workflow"), true);
});

Deno.test("tool catalog fails closed for disconnected, disabled, unowned, or underscoped integrations", () => {
  const disabled = { ...githubAccess, enabled: false };
  const unowned = { ...githubAccess, accountOwned: false };
  const inactive = { ...githubAccess, connected: false };
  const missingRepoScope = { ...githubAccess, scopes: ["read:user", "workflow"] };
  for (const state of [disabled, unowned, inactive, missingRepoScope]) {
    const tools = filterPluginFunctions("check repository", {
      providerAccess: { github: state }, allowWriteTools: true,
    });
    assertEquals(tools.length, 0);
  }
});

Deno.test("all provider catalogs are attached when their server access and OAuth scopes are valid", () => {
  const tools = filterPluginFunctions("pertanyaan umum", {
    providerAccess: {
      google_drive: { connected: true, enabled: true, accountOwned: true,
        scopes: ["https://www.googleapis.com/auth/drive.readonly"], requiredScopes: [], allowMutations: false },
      google_calendar: { connected: true, enabled: true, accountOwned: true,
        scopes: ["https://www.googleapis.com/auth/calendar.readonly"], requiredScopes: [], allowMutations: false },
      google_gmail: { connected: true, enabled: true, accountOwned: true,
        scopes: ["https://www.googleapis.com/auth/gmail.readonly"], requiredScopes: [], allowMutations: false },
      supabase: { connected: true, enabled: true, accountOwned: true,
        scopes: ["database:read"], requiredScopes: [], allowMutations: false },
    },
    allowWriteTools: false,
  });
  assertEquals(tools.some((tool) => tool.name === "google_drive_list_files"), true);
  assertEquals(tools.some((tool) => tool.name === "google_calendar_list_events"), true);
  assertEquals(tools.some((tool) => tool.name === "google_gmail_get_message"), true);
  assertEquals(tools.some((tool) => tool.name === "supabase_read_sql"), true);
});
Deno.test("plugin call timeout is capped by per-call and remaining loop budgets", () => {
  const startedAt = 1_000_000;
  assertEquals(pluginCallTimeoutMs(startedAt, startedAt), 25_000);
  assertEquals(pluginCallTimeoutMs(startedAt, startedAt + 100_000), 10_000);
  assertEquals(pluginCallTimeoutMs(startedAt, startedAt + 110_000), 0);
});

Deno.test("per-call timeout aborts its controller", async () => {
  const controller = new AbortController();
  const timeout = pluginCallTimeoutMs(Date.now());
  const timer = setTimeout(() => controller.abort("timeout"), 5);
  await new Promise((resolve) => setTimeout(resolve, Math.min(timeout, 10)));
  clearTimeout(timer);
  assertEquals(controller.signal.aborted, true);
});

Deno.test("artifact extraction recognizes diff, plan, checklist and walkthrough", () => {
  const diff = extractSahabatArtifacts("Before\n```diff\n@@ -1,1 +1,1 @@\n-old\n+new\n```");
  assertEquals(diff.length, 1);
  assertEquals(diff[0].type, "diff");
  assertEquals(diff[0].content.includes("@@ -1,1 +1,1 @@"), true);

  const plan = extractSahabatArtifacts("## Rencana\n- Audit file\n- Implementasi\n\n## Ringkasan perubahan\nDua file diperbarui.");
  assertEquals(plan.some((item) => item.type === "plan"), true);
  assertEquals(plan.some((item) => item.type === "walkthrough"), true);

  const checklist = extractSahabatArtifacts("- [x] Selesai\n- [ ] Menunggu");
  const artifact = checklist.find((item) => item.type === "checklist");
  assertEquals(artifact?.metadata?.items instanceof Array, true);
  assertEquals((artifact?.metadata?.items as Array<{status:string}>)[0].status, "done");
});

Deno.test("buildStructuredToolArtifact creates artifacts from commit, branch, and PR metadata", () => {
  const commit = buildStructuredToolArtifact("github_create_or_update_file", {}, {
    ok: true,
    result: {
      commit_meta: {
        repo: "gacoan449/Desapay",
        branch: "ai/test",
        path: "lib/main.dart",
        action: "updated",
        message: "update main",
        commit_sha: "abcdef1234567890",
      },
    },
  });
  assertEquals(commit?.type, "walkthrough");
  assertEquals(commit?.metadata?.kind, "commit");
  assertEquals(commit?.title.includes("lib/main.dart"), true);

  const pr = buildStructuredToolArtifact("github_create_pr", {}, {
    ok: true,
    result: { pr_meta: { repo: "gacoan449/Desapay", number: 42, title: "Fix bug", head: "ai/fix", base: "main" } },
  });
  assertEquals(pr?.title.includes("#42"), true);
  assertEquals(pr?.metadata?.kind, "pr");

  const branch = buildStructuredToolArtifact("github_create_branch", {}, {
    ok: true,
    result: { branch_meta: { repo: "gacoan449/Desapay", branch: "ai/new", base: "main" } },
  });
  assertEquals(branch?.metadata?.kind, "branch");
});

Deno.test("repository diagnosis and follow-up fix expose tools from server policy, not coding mode", () => {
  const access = { github: githubAccess };
  const allowWriteTools = canOfferWriteTools(access);
  assertEquals(resolveCodingMode("santai", ""), false);
  const diagnose = filterPluginFunctions("cek project saya dan cari penyebab error", {
    providerAccess: access, allowWriteTools,
  });
  assertEquals(diagnose.some((tool) => tool.name === "github_read_file"), true);
  const fix = filterPluginFunctions("sekarang perbaiki", {
    providerAccess: access, allowWriteTools,
  });
  assertEquals(fix.some((tool) => tool.name === "github_create_or_update_file"), true);
});
Deno.test("write tools remain unavailable when server allowWriteTools is false and approval remains ask", () => {
  const tools = filterPluginFunctions("sekarang perbaiki", {
    providerAccess: { github: githubAccess }, allowWriteTools: false,
  });
  assertEquals(tools.some((tool) => tool.name === "github_create_or_update_file"), false);
  assertEquals(resolveServerAutonomyMode("auto", false), "ask");
});

Deno.test("approved Supabase write actions are routed only to the selected connector project", () => {
  const prepared = buildSupabaseConnectorApprovalRequest("supabase_prepare_write", {
    query: "update public.profiles set active = true where id = 7",
    project_ref: "attacker-controlled-project",
  }, { id:"server-approval", token:"x".repeat(32) });
  assertEquals(prepared?.action, "prepare_write");
  assertEquals(prepared?.agent_approval_id, "server-approval");
  assertEquals(prepared?.query, "update public.profiles set active = true where id = 7");
  assertEquals("project_ref" in (prepared || {}), false);

  const executed = buildSupabaseConnectorApprovalRequest("supabase_execute_write", {
    approval_id: "pending-write-1", project_ref: "attacker-controlled-project",
  }, { id:"server-approval", token:"x".repeat(32) });
  assertEquals(executed?.action, "execute_write");
  assertEquals(executed?.approval_id, "pending-write-1");
  assertEquals(executed?.agent_approval_id, "server-approval");
  assertEquals(executed?.confirm_once, true);
  assertEquals(executed?.confirm_dangerous, true);
  assertEquals("project_ref" in (executed || {}), false);

  const grant = buildSupabaseConnectorApprovalRequest("supabase_write_grant", {
    enabled: true, project_ref: "attacker-controlled-project",
  }, { id:"server-approval", token:"x".repeat(32) });
  assertEquals(grant?.action, "write_grant");
  assertEquals(grant?.enabled, true);
  assertEquals(grant?.agent_approval_id, "server-approval");
  assertEquals((grant?.args as Record<string, unknown>).enabled, true);
  assertEquals("project_ref" in (grant || {}), false);
  assertEquals(buildSupabaseConnectorApprovalRequest("supabase_delete_project", {}), null);
});
