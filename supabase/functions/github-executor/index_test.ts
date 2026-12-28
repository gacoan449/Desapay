import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { hasApprovalCredentials, matchesApprovalPayload } from "./index.ts";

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
