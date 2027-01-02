import { assertEquals } from "jsr:@std/assert@1";
import { isModelHealthy, isValidModelId, resolveReasoningConfig } from "./router.ts";
import { createStreamSanitizer, extractSseData, sanitizeAssistantText } from "./sse.ts";
import { safeErrorMessage } from "./errors.ts";
import { dynamicRedirectUri, escapeDriveQueryTerm } from "../plugins/http.ts";
import {
  describeToolStart,
  isInternalContinuationMessage,
  projectAndTruncateToolResult,
  selectToolsForTurn,
} from "./plugins/registry.ts";

Deno.test("resolveReasoningConfig supports gemma, minimal effort, and unknown models without throwing", () => {
  assertEquals(resolveReasoningConfig("gemma-4-26b-a4b-it", "high").mode, "none");
  assertEquals(resolveReasoningConfig("custom-open-model", "medium").mode, "none");
  assertEquals(resolveReasoningConfig("gemini-2.5-flash", "low").mode, "thinking_budget");
  assertEquals(resolveReasoningConfig("gemini-2.5-flash", "minimal"), { mode: "thinking_budget", thinkingBudget: 0 });
  assertEquals(resolveReasoningConfig("gemini-2.5-flash", "high"), { mode: "thinking_budget", thinkingBudget: 8192 });
  assertEquals(resolveReasoningConfig("gemini-3.1-flash-lite", "minimal"), { mode: "thinking_level", thinkingLevel: "low" });
  assertEquals(resolveReasoningConfig("gemini-3.1-flash-lite", "low").mode, "thinking_level");
  assertEquals(resolveReasoningConfig("gemini-3.1-flash-lite", "high"), { mode: "thinking_level", thinkingLevel: "high" });
  assertEquals(isValidModelId("gemini-2.5-flash"), true);
  assertEquals(isValidModelId("../evil/path"), false);
});

Deno.test("isModelHealthy respects open circuit breaker cooldown", () => {
  const future = new Date(Date.now() + 60_000).toISOString();
  const past = new Date(Date.now() - 60_000).toISOString();
  assertEquals(isModelHealthy("m-open", [{ model_id: "m-open", circuit_state: "open", cooldown_until: future }]), false);
  assertEquals(isModelHealthy("m-cooled", [{ model_id: "m-cooled", circuit_state: "open", cooldown_until: past }]), true);
  assertEquals(isModelHealthy("m-unknown", []), true);
});

Deno.test("sanitizeAssistantText strips thinking tags and role prefixes", () => {
  assertEquals(sanitizeAssistantText("<think>rahasia</think>assistant: Halo!"), "Halo!");
  assertEquals(sanitizeAssistantText("<thought>internal</thought>model: Siap."), "Siap.");
});

Deno.test("createStreamSanitizer strips split thinking tags across chunks", () => {
  const s = createStreamSanitizer();
  const out = s.push("<thi") + s.push("nk>secret reasoning</thi") + s.push("nk>model: Halo ") + s.push("dunia!") + s.flush();
  assertEquals(out, "Halo dunia!");
});

Deno.test("extractSseData preserves meaningful leading indentation", () => {
  assertEquals(extractSseData("data:   const x = 1;"), "  const x = 1;");
  assertEquals(extractSseData("data:{\"ok\":true}"), "{\"ok\":true}");
});

Deno.test("safeErrorMessage redacts tokens, secrets, and stack traces", () => {
  const msg = safeErrorMessage(new Error("fail Bearer secret.token.here AIzaSyDummySecretKey1234567890\n  at foo (/app/x.ts:1:2)"));
  assertEquals(msg.includes("secret.token.here"), false);
  assertEquals(msg.includes("AIzaSyDummySecretKey1234567890"), false);
  assertEquals(msg.includes("/app/x.ts"), false);
});

Deno.test("plugin registry describes file target and truncates verbose repo list", () => {
  const start = describeToolStart("github_read_file", { repo: "gacoan449/Desapay", path: "lib/main.dart" });
  assertEquals(start.target.repo, "gacoan449/Desapay");
  assertEquals(start.target.path, "lib/main.dart");
  assertEquals(start.title.includes("lib/main.dart"), true);

  const followUp = selectToolsForTurn("buka file nomor 2", {
    providerAccess: {
      google_drive: { connected: true, enabled: true, accountOwned: true,
        scopes: ["https://www.googleapis.com/auth/drive.readonly"], requiredScopes: [], allowMutations: false },
    },
    allowWriteTools: false,
  });
  assertEquals(followUp.some((t) => t.name === "google_drive_list_files"), true);
  assertEquals(followUp.some((t) => t.name === "github_create_or_update_file"), false);

  const projected = projectAndTruncateToolResult("github_list_repos", {
    ok: true,
    result: [{ full_name: "gacoan449/Desapay", private: false, default_branch: "main", huge_field: "x".repeat(500) }],
  });
  assertEquals(projected.truncated, false);
  assertEquals("huge_field" in ((projected.payload.result as Array<Record<string, unknown>>)[0]), false);
});

Deno.test("plugin http helpers sanitize drive query and build dynamic redirect URI", () => {
  assertEquals(escapeDriveQueryTerm("a'b\\c\n"), "a\\'b\\\\c");
  assertEquals(
    dynamicRedirectUri("https://example.supabase.co/", "google-callback"),
    "https://example.supabase.co/functions/v1/google-callback",
  );
});

Deno.test("server-owned connected provider access determines tool availability, never prompt keywords", () => {
  const tools = selectToolsForTurn("cek gmail saya", {
    providerAccess: {
      google_gmail: { connected: true, enabled: true, accountOwned: true,
        scopes: ["https://www.googleapis.com/auth/gmail.readonly"], requiredScopes: [], allowMutations: false },
      github: { connected: true, enabled: true, accountOwned: true,
        scopes: ["repo", "read:user"], requiredScopes: [], allowMutations: true },
    },
    allowWriteTools: false,
  });
  const names = tools.map((t) => t.name);
  assertEquals(names.includes("google_gmail_list_messages"), true);
  assertEquals(names.includes("google_gmail_get_message"), true);
  assertEquals(names.includes("github_read_file"), true);
  assertEquals(names.includes("github_create_or_update_file"), false);
});

Deno.test("isInternalContinuationMessage filters legacy post-approval continuation prompts", () => {
  assertEquals(
    isInternalContinuationMessage(
      'Mutasi GitHub "github_create_branch" (repo: gacoan449/Flowa) sudah DISETUJUI dan SELESAI dieksekusi. Jangan minta persetujuan lagi untuk aksi ini; langsung lanjutkan langkah berikutnya.',
    ),
    true,
  );
  assertEquals(isInternalContinuationMessage("cek gmail saya"), false);
  assertEquals(isInternalContinuationMessage("buat branch baru di repo Flowa"), false);
});

Deno.test("GitHub write tools require the explicit server write policy and do not depend on prompt wording", () => {
  const access = {
    github: { connected: true, enabled: true, accountOwned: true,
      scopes: ["repo", "read:user", "workflow"], requiredScopes: [], allowMutations: true },
  };
  assertEquals(selectToolsForTurn("selamat pagi", { providerAccess: access, allowWriteTools: false })
    .some((tool) => tool.name === "github_create_pr"), false);
  assertEquals(selectToolsForTurn("tolong periksa", { providerAccess: access, allowWriteTools: true })
    .some((tool) => tool.name === "github_create_pr"), true);
});
