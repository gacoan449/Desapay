import { normalizeProviderOutputTokens } from "./output_tokens.ts";
import { BaseLlmProvider } from "./base.ts";
import { fetchProvider, readProviderError, normalizeUsage } from "./common.ts";
import type { ProviderRequest, ProviderResponse, ProviderStreamEvent, ProviderToolCall } from "./types.ts";
type Fetcher = typeof fetch;
export class AnthropicProvider extends BaseLlmProvider {
  readonly kind = "anthropic" as const;
  constructor(private readonly apiKey: string, private readonly fetcher: Fetcher = fetch, private readonly baseUrl = "https://api.anthropic.com/v1") {
    super({ streaming: true, functionCalling: true, structuredOutput: false, vision: true, reasoningModes: ["effort"] });
  }
  private body(request: ProviderRequest, stream = false): Record<string, unknown> {
    const messages: Record<string, unknown>[] = request.messages.filter((m) => m.role !== "system").map((m) => ({ role: m.role === "assistant" ? "assistant" : "user", content: m.content }));
    for (const result of request.toolResults ?? []) messages.push({ role: "user", content: [{ type: "tool_result", tool_use_id: result.id, content: JSON.stringify(result.result) }] });
    if (request.vision?.length) {
      const last = messages.at(-1); const parts = [{ type: "text", text: String(last?.content ?? "") }, ...request.vision.map((image) => ({ type: "image", source: { type: "base64", media_type: image.mimeType, data: image.data } }))];
      if (last) last.content = parts;
    }
    return {
      model: request.model, max_tokens: normalizeProviderOutputTokens("anthropic", request.model, request.maxOutputTokens),
      ...(request.system ? { system: request.system } : {}),
      messages,
      ...(request.tools?.length ? { tools: request.tools.map((tool) => ({ name: tool.name, description: tool.description, input_schema: tool.parameters ?? tool.input_schema ?? { type: "object", properties: {} } })) } : {}),
      ...(request.reasoning?.effort ? { output_config: { effort: request.reasoning.effort } } : {}),
      ...(stream ? { stream: true } : {}),
    };
  }
  private parse(raw: Record<string, unknown>): ProviderResponse {
    const content = Array.isArray(raw.content) ? raw.content as Record<string, unknown>[] : [];
    const text = content.filter((item) => item.type === "text" && typeof item.text === "string").map((item) => String(item.text)).join("");
    const toolCalls: ProviderToolCall[] = content.filter((item) => item.type === "tool_use").map((item, i) => ({ id: String(item.id ?? "anthropic-call-" + i), name: String(item.name ?? ""), arguments: item.input && typeof item.input === "object" ? item.input as Record<string, unknown> : {} }));
    return { provider: this.kind, model: String(raw.model ?? ""), text, toolCalls, usage: normalizeUsage(raw.usage), raw };
  }
  async generate(request: ProviderRequest, signal?: AbortSignal): Promise<ProviderResponse> {
    const response = await fetchProvider(this.fetcher, `${this.baseUrl}/messages`, { method: "POST", signal, headers: { "content-type": "application/json", "x-api-key": this.apiKey, "anthropic-version": "2023-06-01" }, body: JSON.stringify(this.body(request)) });
    if (!response.ok) throw await readProviderError(response);
    const result = this.parse(await response.json() as Record<string, unknown>);
    return { ...result, model: result.model || request.model };
  }
  async stream(request: ProviderRequest, onEvent: (event: ProviderStreamEvent) => void, signal?: AbortSignal): Promise<ProviderResponse> {
    const response = await this.fetcher(`${this.baseUrl}/messages`, { method: "POST", signal, headers: { "content-type": "application/json", "x-api-key": this.apiKey, "anthropic-version": "2023-06-01" }, body: JSON.stringify(this.body(request, true)) });
    if (!response.ok) throw await readProviderError(response);
    if (!response.body) throw new Error("provider_stream_body_missing");
    const reader = response.body.getReader(); const decoder = new TextDecoder(); let buffer = ""; let text = ""; let usage = {}; let actualModel = request.model; const calls = new Map<string, ProviderToolCall>();
    try {
      while (true) {
        const { value, done } = await reader.read(); if (done) break;
        buffer += decoder.decode(value, { stream: true }); const frames = buffer.split(/\r?\n\r?\n/); buffer = frames.pop() ?? "";
        for (const frame of frames) {
          const lines = frame.split(/\r?\n/); const eventName = lines.find((line) => line.startsWith("event:"))?.slice(6).trim();
          const data = lines.find((line) => line.startsWith("data:"))?.slice(5).trim(); if (!data) continue;
          const parsed = JSON.parse(data) as Record<string, unknown>;
          if (eventName === "message_start" && parsed.message && typeof parsed.message === "object") {
            const message = parsed.message as Record<string, unknown>;
            if (typeof message.model === "string") actualModel = message.model;
          }
          if (eventName === "content_block_delta") {
            const delta = parsed.delta && typeof parsed.delta === "object" ? parsed.delta as Record<string, unknown> : {};
            if (delta.type === "text_delta" && typeof delta.text === "string") { text += delta.text; onEvent({ type: "text_delta", text: delta.text }); }
            if (delta.type === "input_json_delta") {
              const index = String(parsed.index ?? "0"); const old = calls.get(index);
              if (old) (old as unknown as { rawArgs?: string }).rawArgs = ((old as unknown as { rawArgs?: string }).rawArgs ?? "") + String(delta.partial_json ?? "");
            }
          } else if (eventName === "content_block_start") {
            const block = parsed.content_block && typeof parsed.content_block === "object" ? parsed.content_block as Record<string, unknown> : {};
            if (block.type === "tool_use") calls.set(String(parsed.index ?? "0"), { id: String(block.id ?? ""), name: String(block.name ?? ""), arguments: {} });
          } else if (eventName === "message_delta" && parsed.usage) { usage = normalizeUsage(parsed.usage); onEvent({ type: "usage", usage }); }
        }
      }
    } finally { reader.releaseLock(); }
    const toolCalls = [...calls.values()].map((call) => { const raw = call as unknown as { rawArgs?: string }; if (raw.rawArgs) { try { call.arguments = JSON.parse(raw.rawArgs); } catch { call.arguments = {}; } } return call; });
    for (const toolCall of toolCalls) onEvent({ type: "tool_call", toolCall });
    onEvent({ type: "done" }); return { provider: this.kind, model: actualModel, text, toolCalls, usage };
  }
}
