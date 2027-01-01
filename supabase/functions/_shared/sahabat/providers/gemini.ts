import { normalizeProviderOutputTokens } from "./output_tokens.ts";
import { BaseLlmProvider, assertReasoningCapability } from "./base.ts";
import { classifyProviderError, fetchProvider, normalizeUsage, readProviderError } from "./common.ts";
import type { ProviderRequest, ProviderResponse, ProviderStreamEvent } from "./types.ts";
type Fetcher = typeof fetch;
export class GeminiProvider extends BaseLlmProvider {
  readonly kind = "google_gemini" as const;
  constructor(private readonly apiKey: string, private readonly fetcher: Fetcher = fetch, private readonly baseUrl = "https://generativelanguage.googleapis.com/v1beta") {
    super({ streaming: true, functionCalling: true, structuredOutput: true, vision: true, reasoningModes: ["thinking_budget", "thinking_level"] });
  }
  private body(request: ProviderRequest): Record<string, unknown> {
    assertReasoningCapability(request, this.capabilities);
    const contents: Record<string, unknown>[] = request.messages.filter((m) => m.role !== "system").map((m) => ({
      role: m.role === "assistant" ? "model" : "user", parts: [{ text: m.content }],
    }));
    for (const result of request.toolResults ?? []) contents.push({ role: "user", parts: [{ functionResponse: { name: result.name ?? result.id, response: { result: result.result } } }] });
    if (request.vision?.length) {
      const last = contents.at(-1);
      const parts = Array.isArray(last?.parts) ? last.parts as Record<string, unknown>[] : [];
      for (const image of request.vision) parts.push({ inlineData: { mimeType: image.mimeType, data: image.data } });
      if (last) last.parts = parts;
    }
    const generationConfig: Record<string, unknown> = {};
    generationConfig.maxOutputTokens = normalizeProviderOutputTokens("google_gemini", request.model, request.maxOutputTokens);
    if (request.temperature !== undefined) generationConfig.temperature = request.temperature;
    if (request.structuredOutput) { generationConfig.responseMimeType = "application/json"; generationConfig.responseSchema = request.structuredOutput; }
    if (request.reasoning?.mode === "thinking_budget") generationConfig.thinkingConfig = { thinkingBudget: request.reasoning.thinkingBudget };
    if (request.reasoning?.mode === "thinking_level") generationConfig.thinkingConfig = { thinkingLevel: String(request.reasoning.thinkingLevel ?? "MEDIUM").toUpperCase() };
    return {
      ...(request.system ? { systemInstruction: { parts: [{ text: request.system }] } } : {}),
      contents,
      ...(request.tools?.length ? { tools: [{ functionDeclarations: request.tools }] } : {}),
      generationConfig,
    };
  }
  private parse(model: string, raw: Record<string, unknown>): ProviderResponse {
    const candidates = Array.isArray(raw.candidates) ? raw.candidates as Record<string, unknown>[] : [];
    const content = candidates[0]?.content && typeof candidates[0].content === "object" ? candidates[0].content as Record<string, unknown> : {};
    const parts = Array.isArray(content.parts) ? content.parts as Record<string, unknown>[] : [];
    const text = parts.filter((p) => typeof p.text === "string").map((p) => String(p.text)).join("");
    const toolCalls = parts.flatMap((p, i) => {
      if (!p.functionCall || typeof p.functionCall !== "object") return [];
      const call = p.functionCall as Record<string, unknown>;
      return [{ id: String(call.id ?? "gemini-call-" + i), name: String(call.name ?? ""), arguments: call.args && typeof call.args === "object" ? call.args as Record<string, unknown> : {} }];
    });
    return { provider: this.kind, model, text, toolCalls, usage: normalizeUsage(raw.usageMetadata), reasoningMetadata: raw.usageMetadata && typeof raw.usageMetadata === "object" ? { thoughtsTokenCount: (raw.usageMetadata as Record<string, unknown>).thoughtsTokenCount } : undefined, raw };
  }
  async generate(request: ProviderRequest, signal?: AbortSignal): Promise<ProviderResponse> {
    if (!this.apiKey) throw classifyProviderError(401, undefined, "Gemini API key not configured");
    const response = await fetchProvider(this.fetcher, `${this.baseUrl}/models/${encodeURIComponent(request.model)}:generateContent`, {
      method: "POST", signal, headers: { "content-type": "application/json", "x-goog-api-key": this.apiKey }, body: JSON.stringify(this.body(request)),
    });
    if (!response.ok) throw await readProviderError(response);
    return this.parse(request.model, await response.json() as Record<string, unknown>);
  }
  async stream(request: ProviderRequest, onEvent: (event: ProviderStreamEvent) => void, signal?: AbortSignal): Promise<ProviderResponse> {
    if (!this.apiKey) throw classifyProviderError(401, undefined, "Gemini API key not configured");
    const response = await this.fetcher(`${this.baseUrl}/models/${encodeURIComponent(request.model)}:streamGenerateContent?alt=sse`, {
      method: "POST", signal, headers: { "content-type": "application/json", "x-goog-api-key": this.apiKey }, body: JSON.stringify(this.body(request)),
    });
    if (!response.ok) throw await readProviderError(response);
    if (!response.body) throw new Error("provider_stream_body_missing");
    const reader = response.body.getReader(); const decoder = new TextDecoder(); let buffer = "";
    let text = ""; let usage = {}; const toolCalls: ProviderResponse["toolCalls"] = [];
    try {
      while (true) {
        const { value, done } = await reader.read(); if (done) break;
        buffer += decoder.decode(value, { stream: true });
        const frames = buffer.split(/\r?\n\r?\n/); buffer = frames.pop() ?? "";
        for (const frame of frames) {
          const data = frame.split(/\r?\n/).find((line) => line.startsWith("data:"))?.slice(5).trim();
          if (!data) continue;
          const parsed = JSON.parse(data) as Record<string, unknown>;
          const result = this.parse(request.model, parsed);
          if (result.text) { text += result.text; onEvent({ type: "text_delta", text: result.text }); }
          if (result.toolCalls.length) { toolCalls.push(...result.toolCalls); for (const toolCall of result.toolCalls) onEvent({ type: "tool_call", toolCall }); }
          if (Object.keys(result.usage).length) { usage = result.usage; onEvent({ type: "usage", usage: result.usage }); }
        }
      }
    } finally { reader.releaseLock(); }
    const result = { provider: this.kind, model: request.model, text, toolCalls, usage, raw: undefined };
    onEvent({ type: "done" }); return result;
  }
}
