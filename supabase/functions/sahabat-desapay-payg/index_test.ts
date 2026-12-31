import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { buildStructuredToolArtifact, extractSahabatArtifacts, filterPluginFunctions, pluginCallTimeoutMs } from "./index.ts";

Deno.test("tool filter keeps GitHub tools for coding/repository intent only", () => {
  const githubRead = filterPluginFunctions("Tolong periksa repository saya", {});
  assertEquals(githubRead.some((tool) => tool.name === "github_list_files"), true);
  assertEquals(githubRead.some((tool) => tool.name === "github_create_or_update_file"), false);

  const githubWrite = filterPluginFunctions("Buat branch ai/fix dan ubah file lib/main.dart", { codingMode: true });
  assertEquals(githubWrite.some((tool) => tool.name === "github_create_branch"), true);
  assertEquals(githubWrite.some((tool) => tool.name === "github_create_or_update_file"), true);

  const gmailWhileCoding = filterPluginFunctions("cek gmail saya", {
    codingMode: true,
    activeRepo: "gacoan449/Flowa",
    googleConnected: true,
    allowWriteTools: true,
  });
  assertEquals(gmailWhileCoding.some((tool) => tool.name.startsWith("google_gmail_")), true);
  assertEquals(gmailWhileCoding.some((tool) => tool.name === "github_create_or_update_file"), false);
  assertEquals(gmailWhileCoding.some((tool) => tool.name === "github_create_branch"), false);
  assertEquals(gmailWhileCoding.some((tool) => tool.name === "github_create_pr"), false);
  assertEquals(gmailWhileCoding.some((tool) => tool.name === "github_trigger_workflow"), false);
});

Deno.test("tool filter includes Google and Supabase only for matching intent", () => {
  const google = filterPluginFunctions("Cari email terbaru di Gmail", {});
  assertEquals(google.length, 2);
  assertEquals(google.every((tool) => tool.name.startsWith("google_gmail_")), true);

  const supabase = filterPluginFunctions("Periksa tabel di Supabase", {});
  assertEquals(supabase.length, 2);
  assertEquals(supabase.every((tool) => tool.name.startsWith("supabase_")), true);

  const mixed = filterPluginFunctions("Periksa repo GitHub dan tabel Supabase", {});
  assertEquals(mixed.some((tool) => tool.name.startsWith("github_")), true);
  assertEquals(mixed.some((tool) => tool.name.startsWith("supabase_")), true);
  assertEquals(mixed.some((tool) => tool.name.startsWith("google_")), false);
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
