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
  assertEquals(resolveReasoningConfig("gemini-3.1-flash-lite", "minimal"), { mode: "thinking_level", thinkingLevel: "low" });
  assertEquals(resolveReasoningConfig("gemini-3.1-flash-lite", "low").mode, "thinking_level");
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
    allowWriteTools: false,
    historyTexts: ["cek daftar file di google drive saya"],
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

Deno.test("selectToolsForTurn closes GitHub write tools for cek gmail saya while codingMode and activeRepo are active", () => {
  const tools = selectToolsForTurn("cek gmail saya", {
    activeRepo: "gacoan449/Flowa",
    codingMode: true,
    googleConnected: true,
    allowWriteTools: true,
  });
  const names = tools.map((t) => t.name);
  assertEquals(names.includes("google_gmail_list_messages"), true);
  assertEquals(names.includes("google_gmail_get_message"), true);
  assertEquals(names.includes("github_create_or_update_file"), false);
  assertEquals(names.includes("github_create_branch"), false);
  assertEquals(names.includes("github_create_pr"), false);
  assertEquals(names.includes("github_trigger_workflow"), false);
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

Deno.test("selectToolsForTurn opens GitHub write tools for natural action phrases", () => {
  for (const phrase of ["bisa buatin PR sekarang?", "gas buat branch ai/fix"]) {
    const tools = selectToolsForTurn(phrase, {
      activeRepo: "gacoan449/Flowa",
      codingMode: true,
      allowWriteTools: true,
    });
    const names = tools.map((t) => t.name);
    assertEquals(names.includes("github_create_pr"), true, `expected write tools for: ${phrase}`);
    assertEquals(names.includes("github_create_branch"), true, `expected write tools for: ${phrase}`);
  }
});
