import { assertEquals } from "jsr:@std/assert@1";
import { isModelHealthy, resolveReasoningConfig } from "./router.ts";
import { sanitizeAssistantText } from "./sse.ts";
import { safeErrorMessage } from "./errors.ts";
import { dynamicRedirectUri, escapeDriveQueryTerm } from "../plugins/http.ts";

Deno.test("resolveReasoningConfig supports gemma and unknown models without throwing", () => {
  assertEquals(resolveReasoningConfig("gemma-4-26b-a4b-it", "high").mode, "none");
  assertEquals(resolveReasoningConfig("custom-open-model", "medium").mode, "none");
  assertEquals(resolveReasoningConfig("gemini-2.5-flash", "low").mode, "thinking_budget");
  assertEquals(resolveReasoningConfig("gemini-3.1-flash-lite", "low").mode, "thinking_level");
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

Deno.test("safeErrorMessage redacts tokens, secrets, and stack traces", () => {
  const msg = safeErrorMessage(new Error("fail Bearer secret.token.here\n  at foo (/app/x.ts:1:2)"));
  assertEquals(msg.includes("secret.token.here"), false);
  assertEquals(msg.includes("/app/x.ts"), false);
});

Deno.test("plugin http helpers sanitize drive query and build dynamic redirect URI", () => {
  assertEquals(escapeDriveQueryTerm("a'b\\c\n"), "a\\'b\\\\c");
  assertEquals(
    dynamicRedirectUri("https://example.supabase.co/", "google-callback"),
    "https://example.supabase.co/functions/v1/google-callback",
  );
});
