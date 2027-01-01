import { normalizeProviderOutputTokens } from "./output_tokens.ts";
import { BaseLlmProvider } from "./base.ts";
import { fetchProvider, readProviderError, normalizeUsage } from "./common.ts";
import type { ProviderRequest, ProviderResponse, ProviderStreamEvent, ProviderToolCall } from "./types.ts";
type Fetcher = typeof fetch;
export class OpenAIProvider extends BaseLlmProvider {
  readonly kind = "openai" as const;
  constructor(private readonly apiKey: string, private readonly fetcher: Fetcher = fetch, private readonly baseUrl = "https://api.openai.com/v1") {
    super({ streaming: true, functionCalling: true, structuredOutput: true, vision: true, reasoningModes: ["effort"] });
  }
  private body(request: ProviderRequest, stream = false): Record<string, unknown> {
    const messages: Record<string, unknown>[] = [];
    if (request.system) messages.push({ role: "system", content: request.system });
    for (const message of request.messages) messages.push({ role: message.role === "tool" ? "tool" : message.role, content: message.content, ...(message.toolCallId ? { tool_call_id: message.toolCallId } : {}) });
    for (const result of request.toolResults ?? []) messages.push({ role: "tool", tool_call_id: result.id, content: JSON.stringify(result.result) });
    if (request.vision?.length) {
      const last = messages.at(-1);
      const parts = [{ type: "text", text: String(last?.content ?? "") }, ...request.vision.map((image) => ({ type: "image_url", image_url: { url: `data:${image.mimeType};base64,${image.data}` } }))];
      if (last) last.content = parts;
    }
    return {
      model: request.model, messages,
      max_tokens: normalizeProviderOutputTokens("openai", request.model, request.maxOutputTokens),
      ...(request.temperature !== undefined ? { temperature: request.temperature } : {}),
      ...(request.tools?.length ? { tools: request.tools } : {}),
      ...(request.structuredOutput ? { response_format: { type: "json_schema", json_schema: request.structuredOutput } } : {}),
      ...(request.reasoning?.effort ? { reasoning_effort: request.reasoning.effort } : {}),
      ...(stream ? { stream: true, stream_options: { include_usage: true } } : {}),
    };
  }
  private parse(raw: Record<string, unknown>): ProviderResponse {
    const choices = Array.isArray(raw.choices) ? raw.choices as Record<string, unknown>[] : [];
    const message = choices[0]?.message && typeof choices[0].message === "object" ? choices[0].message as Record<string, unknown> : {};
    const calls = Array.isArray(message.tool_calls) ? message.tool_calls as Record<string, unknown>[] : [];
    const toolCalls: ProviderToolCall[] = calls.map((call, i) => {
      const fn = call.function && typeof call.function === "object" ? call.function as Record<string, unknown> : {};
      let args: Record<string, unknown> = {};
      try { args = JSON.parse(String(fn.arguments ?? "{}")); } catch { args = {}; }
      return { id: String(call.id ?? "openai-call-" + i), name: String(fn.name ?? ""), arguments: args };
    });
    return { provider: this.kind, model: String(raw.model ?? ""), text: typeof message.content === "string" ? message.content : "", toolCalls, usage: normalizeUsage(raw.usage), raw };
  }
  async generate(request: ProviderRequest, signal?: AbortSignal): Promise<ProviderResponse> {
    const response = await fetchProvider(this.fetcher, `${this.baseUrl}/chat/completions`, { method: "POST", signal, headers: { "content-type": "application/json", authorization: `Bearer ${this.apiKey}` }, body: JSON.stringify(this.body(request)) });
    if (!response.ok) throw await readProviderError(response);
    const result = this.parse(await response.json() as Record<string, unknown>);
    return { ...result, model: result.model || request.model };
  }
  async stream(request: ProviderRequest, onEvent: (event: ProviderStreamEvent) => void, signal?: AbortSignal): Promise<ProviderResponse> {
    const response = await this.fetcher(`${this.baseUrl}/chat/completions`, { method: "POST", signal, headers: { "content-type": "application/json", authorization: `Bearer ${this.apiKey}` }, body: JSON.stringify(this.body(request, true)) });
    if (!response.ok) throw await readProviderError(response);
    if (!response.body) throw new Error("provider_stream_body_missing");
    const reader = response.body.getReader(); const decoder = new TextDecoder(); let buffer = ""; let text = ""; let usage = {}; let actualModel = request.model; const calls = new Map<number, ProviderToolCall>();
    try {
      while (true) {
        const { value, done } = await reader.read(); if (done) break;
        buffer += decoder.decode(value, { stream: true }); const frames = buffer.split(/\r?\n\r?\n/); buffer = frames.pop() ?? "";
        for (const frame of frames) {
          const data = frame.split(/\r?\n/).find((line) => line.startsWith("data:"))?.slice(5).trim();
          if (!data || data === "[DONE]") continue;
          const parsed = JSON.parse(data) as Record<string, unknown>;
          if (typeof parsed.model === "string") actualModel = parsed.model;
          const choice = (Array.isArray(parsed.choices) ? parsed.choices[0] : undefined) as Record<string, unknown> | undefined;
          const delta = choice?.delta && typeof choice.delta === "object" ? choice.delta as Record<string, unknown> : {};
          if (typeof delta.content === "string" && delta.content) { text += delta.content; onEvent({ type: "text_delta", text: delta.content }); }
          const toolDeltas = Array.isArray(delta.tool_calls) ? delta.tool_calls as Record<string, unknown>[] : [];
          for (const item of toolDeltas) {
            const index = Number(item.index ?? 0); const fn = item.function && typeof item.function === "object" ? item.function as Record<string, unknown> : {};
            const old = calls.get(index) ?? { id: String(item.id ?? "openai-call-" + index), name: "", arguments: {} };
            if (typeof fn.name === "string") old.name += fn.name;
            if (typeof fn.arguments === "string") (old as unknown as { rawArgs?: string }).rawArgs = ((old as unknown as { rawArgs?: string }).rawArgs ?? "") + fn.arguments;
            calls.set(index, old);
          }
          if (parsed.usage) { usage = normalizeUsage(parsed.usage); onEvent({ type: "usage", usage }); }
        }
      }
    } finally { reader.releaseLock(); }
    const toolCalls = [...calls.values()].map((call) => {
      const raw = call as unknown as { rawArgs?: string }; if (raw.rawArgs) { try { call.arguments = JSON.parse(raw.rawArgs); } catch { call.arguments = {}; } } return call;
    });
    for (const toolCall of toolCalls) onEvent({ type: "tool_call", toolCall });
    onEvent({ type: "done" });
    return { provider: this.kind, model: actualModel, text, toolCalls, usage };
  }
}
