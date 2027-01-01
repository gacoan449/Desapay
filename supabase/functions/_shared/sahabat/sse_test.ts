import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { formatSseEvent } from "./sse.ts";

Deno.test("SSE v2 metadata is additive and preserves legacy event and fields", () => {
  const bytes = formatSseEvent(new TextEncoder(), "tool_result", { ok:true, tool:"github_read_file" }, 7);
  const text = new TextDecoder().decode(bytes);
  assertStringIncludes(text, "id: 7");
  assertStringIncludes(text, "event: tool_result");
  const payload = JSON.parse(text.split("data: ")[1].trim()) as Record<string, unknown>;
  assertEquals(payload.ok, true);
  assertEquals(payload.tool, "github_read_file");
  assertEquals(payload.schema_version, 2);
  assertEquals(payload.event_version, 2);
});
Deno.test("SSE v2 wraps primitive payloads without dropping their value", () => {
  const text = new TextDecoder().decode(formatSseEvent(new TextEncoder(), "text_delta", "hello"));
  const payload = JSON.parse(text.split("data: ")[1].trim());
  assertEquals(payload.data, "hello");
  assertEquals(payload.schema_version, 2);
});
