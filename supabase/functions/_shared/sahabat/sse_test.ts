import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { createSseTerminalEmitter, formatSseEvent, resolveSseTerminalEvent, sseV2Aliases } from "./sse.ts";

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

Deno.test("SSE v2 aliases preserve legacy events and expose the requested event vocabulary", () => {
  assertEquals(sseV2Aliases("delta", { text: "hi" })[0].event, "text_delta");
  assertEquals(sseV2Aliases("thought_summary", { summary: "safe" })[0].event, "reasoning_summary");
  const running = sseV2Aliases("tool_step", { status: "running" }).map((item) => item.event);
  assertEquals(running.includes("tool_start"), true);
  assertEquals(running.includes("tool_status"), true);
  const done = sseV2Aliases("tool_step", { status: "done" }).map((item) => item.event);
  assertEquals(done.includes("tool_result"), true);
});

Deno.test("SSE terminal resolver covers normal, exceptional, already-terminal, and disconnected paths", () => {
  assertEquals(resolveSseTerminalEvent(false, false)?.event, "done");
  assertEquals(resolveSseTerminalEvent(false, false, new Error("failed"))?.event, "error");
  assertEquals(resolveSseTerminalEvent(true, false), null);
  assertEquals(resolveSseTerminalEvent(false, true), null);
  assertEquals(resolveSseTerminalEvent(false, false, undefined, true)?.event, "error");
});
Deno.test("terminal emitter sends exactly one done or error event", () => {
  const success:string[]=[];
  const done=createSseTerminalEmitter(event=>success.push(event));
  done.emit("done",{status:"completed"});done.emit("done",{status:"again"});done.emit("error",{});
  assertEquals(success,["done"]);
  const failure:string[]=[];
  const error=createSseTerminalEmitter(event=>failure.push(event));
  error.emit("error",{code:"failed"});error.emit("done",{});
  assertEquals(failure,["error"]);
});
Deno.test("server timeout is terminal error while client disconnect suppresses terminal writes", () => {
  assertEquals(resolveSseTerminalEvent(false,false,undefined,true)?.event,"error");
  assertEquals(resolveSseTerminalEvent(false,true,undefined,true),null);
});
