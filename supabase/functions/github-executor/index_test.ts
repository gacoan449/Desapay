import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { applyExactTextPatches, hasApprovalCredentials, matchesApprovalPayload, sanitizeWorkflowLog } from "./index.ts";

Deno.test("GitHub mutating tools reject missing approval id or token", () => {
  for (const name of [
    "github_create_or_update_file",
    "github_create_pr",
    "github_trigger_workflow",
    "github_create_branch",
  ]) {
    assertEquals(hasApprovalCredentials(name, {}), false);
    assertEquals(hasApprovalCredentials(name, { approval_id: "approval-1" }), false);
    assertEquals(hasApprovalCredentials(name, { approval_token: "x".repeat(40) }), false);
    assertEquals(hasApprovalCredentials(name, { approval_id: "approval-1", approval_token: "x".repeat(40) }), true);
  }
});

Deno.test("read-only GitHub tools do not require approval credentials", () => {
  assertEquals(hasApprovalCredentials("github_list_files", {}), true);
  assertEquals(hasApprovalCredentials("github_read_file", {}), true);
});

Deno.test("approval token is bound to the exact stored tool payload", () => {
  const stored = {
    tool_name: "github_create_or_update_file",
    args: { repo: "owner/repo", path: "lib/a.dart", branch: "feature/x", content: "approved" },
  };
  assertEquals(
    matchesApprovalPayload("github_create_or_update_file", stored, {
      content: "approved", branch: "feature/x", path: "lib/a.dart", repo: "owner/repo",
    }),
    true,
  );
  assertEquals(
    matchesApprovalPayload("github_create_or_update_file", stored, {
      repo: "owner/repo", path: "lib/a.dart", branch: "feature/x", content: "tampered",
    }),
    false,
  );
  assertEquals(matchesApprovalPayload("github_create_pr", stored, stored.args), false);
});

Deno.test("GitHub Actions logs redact credentials and cap untrusted output", () => {
  const token = "ghp_" + "a".repeat(36);
  const raw = [
    "Authorization: Bearer abcdef123456",
    "GITHUB_TOKEN=" + token,
    '"access_token":"oauth-secret-value"',
    "ordinary workflow output",
  ].join("\\n");
  const safe = sanitizeWorkflowLog(raw, 1000);
  assertEquals(safe.log.includes("abcdef123456"), false);
  assertEquals(safe.log.includes(token), false);
  assertEquals(safe.log.includes("oauth-secret-value"), false);
  assertEquals(safe.log.includes("ordinary workflow output"), true);
  const capped = sanitizeWorkflowLog("x".repeat(120), 40);
  assertEquals(capped.log.length, 40);
  assertEquals(capped.truncated, true);
});

Deno.test("targeted GitHub patches require exact unique matches", () => {
  assertEquals(applyExactTextPatches("alpha\\nbeta\\ngamma", [
    { search: "beta", replace: "BETA" },
  ]), "alpha\\nBETA\\ngamma");
  let duplicateRejected = false;
  try { applyExactTextPatches("same same", [{ search: "same", replace: "new" }]); }
  catch { duplicateRejected = true; }
  assertEquals(duplicateRejected, true);
  let missingRejected = false;
  try { applyExactTextPatches("alpha", [{ search: "missing", replace: "new" }]); }
  catch { missingRejected = true; }
  assertEquals(missingRejected, true);
});
