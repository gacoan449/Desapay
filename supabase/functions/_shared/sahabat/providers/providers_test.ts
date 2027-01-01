import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { GeminiProvider } from "./gemini.ts";
import { OpenAIProvider } from "./openai.ts";
import { AnthropicProvider } from "./anthropic.ts";
import { classifyProviderError, readProviderError } from "./common.ts";
import { generateWithFallback, withProviderStreamRetry } from "./retry.ts";
import { normalizeProviderOutputTokens } from "./output_tokens.ts";
import type { LlmProvider, ProviderRequest, ProviderResponse } from "./types.ts";

const request: ProviderRequest = { model: "test-model", system: "system", messages: [{ role: "user", content: "hello" }], maxOutputTokens: 128 };
const jsonFetch = (body: unknown, status = 200, headers?: HeadersInit): typeof fetch => async () => new Response(JSON.stringify(body), { status, headers });
Deno.test("Gemini adapter parses usage/tool calls and gates unsupported reasoning", async () => {
  const provider = new GeminiProvider("mock-key", jsonFetch({ candidates: [{ content: { parts: [{ text: "ok" }, { functionCall: { name: "lookup", args: { q: "x" } } }] } }], usageMetadata: { promptTokenCount: 3, candidatesTokenCount: 4 } }));
  const result = await provider.generate({ ...request, model: "gemma-4-26b-a4b-it" });
  assertEquals(result.provider, "google_gemini");
  assertEquals(result.model, "gemma-4-26b-a4b-it");
  assertEquals(result.text, "ok");
  assertEquals(result.toolCalls[0].name, "lookup");
  assertEquals(result.usage.inputTokens, 3);
  await assertRejects(() => provider.generate({ ...request, reasoning: { mode: "effort", effort: "high" } }), Error, "unsupported");
});
Deno.test("OpenAI adapter maps tool calls, tool results, structured output and usage", async () => {
  let body: Record<string, unknown> = {};
  const fetcher: typeof fetch = async (_input, init) => { body = JSON.parse(String(init?.body)); return new Response(JSON.stringify({ model: "gpt-mock", choices: [{ message: { content: "done", tool_calls: [{ id: "c1", function: { name: "read", arguments: "{\"path\":\"a\"}" } }] } }], usage: { prompt_tokens: 5, completion_tokens: 6 } })); };
  const provider = new OpenAIProvider("mock-key", fetcher);
  const result = await provider.generate({ ...request, tools: [{ type: "function", function: { name: "read" } }], toolResults: [{ id: "c0", result: { ok: true } }], structuredOutput: { name: "out" } });
  assertEquals(result.provider, "openai");
  assertEquals(result.model, "gpt-mock");
  assertEquals(result.toolCalls[0].arguments.path, "a");
  assertEquals(result.usage.totalTokens, 11);
  assertEquals(Array.isArray(body.messages), true);
  assertEquals(body.response_format !== undefined, true);
});
Deno.test("Anthropic adapter parses tool use and usage", async () => {
  const provider = new AnthropicProvider("mock-key", jsonFetch({ model: "claude-mock", content: [{ type: "text", text: "answer" }, { type: "tool_use", id: "t1", name: "search", input: { q: "x" } }], usage: { input_tokens: 7, output_tokens: 8 } }));
  const result = await provider.generate(request);
  assertEquals(result.provider, "anthropic");
  assertEquals(result.model, "claude-mock");
  assertEquals(result.toolCalls[0].name, "search");
  assertEquals(result.usage.totalTokens, 15);
});
Deno.test("provider stream parses text and usage for OpenAI", async () => {
  const sse = 'data: {"model":"gpt-stream-actual","choices":[{"delta":{"content":"hi"}}]}\n\ndata: {"choices":[],"usage":{"prompt_tokens":2,"completion_tokens":1}}\n\ndata: [DONE]\n\n';
  const fetcher: typeof fetch = async () => new Response(new ReadableStream({ start(controller) { controller.enqueue(new TextEncoder().encode(sse)); controller.close(); } }), { headers: { "content-type": "text/event-stream" } });
  const provider = new OpenAIProvider("mock-key", fetcher); const events: string[] = [];
  const result = await provider.stream(request, (event) => { if (event.type === "text_delta") events.push(event.text ?? ""); });
  assertEquals(result.text, "hi"); assertEquals(result.model, "gpt-stream-actual"); assertEquals(events, ["hi"]); assertEquals(result.usage.totalTokens, 3);
});
Deno.test("429 Retry-After is parsed and auth/bad request are not retryable", async () => {
  const error = await readProviderError(new Response("{}", { status: 429, headers: { "retry-after": "2" } }));
  assertEquals(error.kind, "rate_limit"); assertEquals(error.retryable, true); assertEquals(error.retryAfterMs, 2000);
  assertEquals(classifyProviderError(401).retryable, false);
  assertEquals(classifyProviderError(403).kind, "auth");
  assertEquals(classifyProviderError(400).kind, "bad_request");
});
Deno.test("fallback occurs only for retryable errors and reports actual provider model", async () => {
  let called = 0;
  const make = (failure: "retryable" | "auth" | "success", provider: "openai" | "anthropic"): LlmProvider => ({
    kind: provider, capabilities: { streaming: true, functionCalling: true, structuredOutput: true, vision: true, reasoningModes: [] },
    generate: async () => {
      called++;
      if (failure === "auth") throw classifyProviderError(401);
      if (failure === "retryable") throw classifyProviderError(503);
      return { provider, model: provider + "-actual", text: "ok", toolCalls: [], usage: {} };
    },
    stream: async () => { throw new Error("unused"); }, functionCalling: async () => { throw new Error("unused"); },
    toolResults: async () => { throw new Error("unused"); }, structuredOutput: async () => { throw new Error("unused"); }, vision: async () => { throw new Error("unused"); },
  });
  const fallback = await generateWithFallback([{ provider: make("retryable", "openai"), request }, { provider: make("success", "anthropic"), request }], { maxRetries: 0, baseDelayMs: 1, maxDelayMs: 5, jitterRatio: 0 });
  assertEquals(fallback.provider, "anthropic"); assertEquals(fallback.model, "anthropic-actual"); assertEquals(called, 2);
  called = 0;
  await assertRejects(() => generateWithFallback([{ provider: make("auth", "openai"), request }, { provider: make("success", "anthropic"), request }], { maxRetries: 0, baseDelayMs: 1, maxDelayMs: 5, jitterRatio: 0 }));
  assertEquals(called, 1);
});
Deno.test("pre-cancelled request does not call provider network", async () => {
  let called = false; const controller = new AbortController(); controller.abort();
  const provider = new OpenAIProvider("mock-key", async () => { called = true; return new Response("{}"); });
  await assertRejects(() => provider.generate(request, controller.signal));
  assertEquals(called, false);
});

Deno.test("Anthropic streaming parses text deltas and tool use blocks", async () => {
  const sse = [
    'event: message_start\ndata: {"type":"message_start","message":{"model":"claude-stream-actual"}}\n\n',
    'event: content_block_start\ndata: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}\n\n',
    'event: content_block_delta\ndata: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"hello"}}\n\n',
    'event: content_block_start\ndata: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t2","name":"lookup","input":{}}}\n\n',
    'event: content_block_delta\ndata: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\\"q\\":\\"x\\"}"}}\n\n',
    'event: message_delta\ndata: {"type":"message_delta","usage":{"output_tokens":4}}\n\n',
  ].join("");
  const fetcher: typeof fetch = async () => new Response(new ReadableStream({ start(controller) { controller.enqueue(new TextEncoder().encode(sse)); controller.close(); } }));
  const provider = new AnthropicProvider("mock-key", fetcher); const events: string[] = [];
  const result = await provider.stream(request, (event) => { if (event.type === "text_delta") events.push(event.text ?? ""); });
  assertEquals(result.text, "hello"); assertEquals(result.model, "claude-stream-actual"); assertEquals(events, ["hello"]); assertEquals(result.toolCalls[0].name, "lookup");
});
Deno.test("Gemini streaming parses text, tool calls and usage", async () => {
  const sse = 'data: {"candidates":[{"content":{"parts":[{"text":"g-"},{"functionCall":{"name":"lookup","args":{"id":1}}}]}}],"usageMetadata":{"promptTokenCount":2,"candidatesTokenCount":3}}\n\n';
  const fetcher: typeof fetch = async () => new Response(new ReadableStream({ start(controller) { controller.enqueue(new TextEncoder().encode(sse)); controller.close(); } }));
  const provider = new GeminiProvider("mock-key", fetcher); const events: string[] = [];
  const result = await provider.stream(request, (event) => { if (event.type === "text_delta") events.push(event.text ?? ""); });
  assertEquals(result.text, "g-"); assertEquals(result.toolCalls[0].name, "lookup"); assertEquals(result.usage.totalTokens, 5); assertEquals(events, ["g-"]);
});
Deno.test("vision capability maps images and structured output is gated", async () => {
  let body: Record<string, unknown> = {};
  const fetcher: typeof fetch = async (_input, init) => { body = JSON.parse(String(init?.body)); return new Response(JSON.stringify({ choices: [{ message: { content: "ok" } }] })); };
  const provider = new OpenAIProvider("mock-key", fetcher);
  await provider.vision(request, [{ mimeType: "image/png", data: "aGVsbG8=" }]);
  const messages = body.messages as Array<Record<string, unknown>>;
  assertEquals(Array.isArray(messages.at(-1)?.content), true);
  const anthropic = new AnthropicProvider("mock-key", jsonFetch({ model: "claude-mock", content: [], usage: {} }));
  await assertRejects(() => anthropic.structuredOutput(request, { type: "object" }), Error, "unsupported");
});
Deno.test("retry helper retries rate limits and honors Retry-After", async () => {
  const { withProviderRetry } = await import("./retry.ts");
  let attempts = 0; const started = Date.now();
  const result = await withProviderRetry(async () => {
    attempts++;
    if (attempts === 1) { const error = classifyProviderError(429, 5); throw error; }
    return "ok";
  }, { maxRetries: 1, baseDelayMs: 1, maxDelayMs: 20, jitterRatio: 0 });
  assertEquals(result, "ok"); assertEquals(attempts, 2); assertEquals(Date.now() - started >= 4, true);
});

Deno.test("network timeout is classified as retryable while user cancellation is not", async () => {
  const timedSignal = AbortSignal.timeout(5);
  const timeoutFetcher: typeof fetch = async (_input, init) => await new Promise<Response>((_resolve, reject) => {
    init?.signal?.addEventListener("abort", () => reject(init.signal?.reason), { once: true });
  });
  const provider = new OpenAIProvider("mock-key", timeoutFetcher);
  const error = await assertRejects(() => provider.generate(request, timedSignal));
  assertEquals((error as { retryable?: boolean }).retryable, true);
  const cancelled = new AbortController(); cancelled.abort();
  const cancelledError = await assertRejects(() => provider.generate(request, cancelled.signal));
  assertEquals((cancelledError as { retryable?: boolean }).retryable, false);
});

Deno.test("retry helper retries plain timeout exceptions", async () => {
  const { withProviderRetry } = await import("./retry.ts");
  let attempts = 0;
  const result = await withProviderRetry(async () => {
    attempts++;
    if (attempts === 1) throw new DOMException("request timed out", "TimeoutError");
    return "recovered";
  }, { maxRetries: 1, baseDelayMs: 1, maxDelayMs: 5, jitterRatio: 0 });
  assertEquals(result, "recovered");
  assertEquals(attempts, 2);
});

Deno.test("provider output token limits cap oversized and invalid values safely", () => {
  assertEquals(normalizeProviderOutputTokens("google_gemini", "gemini-3.1-flash-lite", 1_000_000), 8192);
  assertEquals(normalizeProviderOutputTokens("openai", "gpt-test", null), 2048);
  assertEquals(normalizeProviderOutputTokens("anthropic", "claude-test", 0), 2048);
  assertEquals(normalizeProviderOutputTokens("google_gemini", "gemma-4-26b-a4b-it", -10), 2048);
  assertEquals(normalizeProviderOutputTokens("openai", "gpt-test", Number.NaN), 2048);
  assertEquals(normalizeProviderOutputTokens("anthropic", "claude-test", 9000, 2048), 2048);
  assertEquals(normalizeProviderOutputTokens("google_gemini", "gemini-3.1-flash-lite", 5000, 4096), 4096);
});

Deno.test("provider adapters never forward one million output tokens", async () => {
  const bodies: Array<Record<string, unknown>> = [];
  const fetcher: typeof fetch = async (_input, init) => {
    bodies.push(JSON.parse(String(init?.body)) as Record<string, unknown>);
    return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: "ok" }] } }] }));
  };
  await new GeminiProvider("key", fetcher).generate({ ...request, maxOutputTokens: 1_000_000 });
  const geminiConfig = bodies[0].generationConfig as Record<string, unknown>;
  assertEquals(geminiConfig.maxOutputTokens, 8192);
  const openaiFetch: typeof fetch = async (_input, init) => {
    bodies.push(JSON.parse(String(init?.body)) as Record<string, unknown>);
    return new Response(JSON.stringify({ choices: [{ message: { content: "ok" } }] }));
  };
  await new OpenAIProvider("key", openaiFetch).generate({ ...request, maxOutputTokens: 1_000_000 });
  assertEquals(bodies[1].max_tokens, 8192);
  const anthropicFetch: typeof fetch = async (_input, init) => {
    bodies.push(JSON.parse(String(init?.body)) as Record<string, unknown>);
    return new Response(JSON.stringify({ content: [{ type: "text", text: "ok" }], usage: {} }));
  };
  await new AnthropicProvider("key", anthropicFetch).generate({ ...request, maxOutputTokens: 1_000_000 });
  assertEquals(bodies[2].max_tokens, 8192);
});

Deno.test("stream retry publishes text deltas from only the successful attempt", async () => {
  let attempts = 0;
  const published: string[] = [];
  const result = await withProviderStreamRetry(async (onAttemptText) => {
    attempts++;
    if (attempts === 1) {
      onAttemptText("partial from failed attempt");
      throw Object.assign(new Error("temporary stream interruption"), { retryable: true });
    }
    onAttemptText("final ");
    onAttemptText("answer");
    return "complete";
  }, (delta) => published.push(delta), {
    maxRetries: 1, baseDelayMs: 1, maxDelayMs: 1, jitterRatio: 0,
  });
  assertEquals(result, "complete");
  assertEquals(attempts, 2);
  assertEquals(published, ["final ", "answer"]);
});
