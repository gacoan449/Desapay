import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { hasApprovalCredentials } from "./index.ts";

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
