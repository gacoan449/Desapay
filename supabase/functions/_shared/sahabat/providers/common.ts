import type { ProviderError, ProviderErrorKind, ProviderRequest, ProviderResponse, ProviderStreamEvent, ProviderUsage } from "./types.ts";

export function retryAfterMs(headers: Headers, now = Date.now()): number | undefined {
  const value = headers.get("retry-after");
  if (!value) return undefined;
  const seconds = Number(value);
  if (Number.isFinite(seconds) && seconds >= 0) return Math.min(300_000, Math.ceil(seconds * 1000));
  const date = Date.parse(value);
  return Number.isFinite(date) ? Math.max(0, Math.min(300_000, date - now)) : undefined;
}
export function classifyProviderError(status: number, retryAfter?: number, message = "provider request failed"): ProviderError {
  const kind: ProviderErrorKind = status === 401 || status === 403 ? "auth"
    : status === 400 || status === 404 || status === 422 ? "bad_request"
    : status === 429 ? "rate_limit"
    : status >= 500 || status === 408 || status === 409 || status === 425 ? "retryable" : "unknown";
  const error = new Error(message) as ProviderError;
  error.kind = kind; error.status = status; error.retryAfterMs = retryAfter;
  error.retryable = kind === "retryable" || kind === "rate_limit";
  return error;
}
export async function readProviderError(response: Response): Promise<ProviderError> {
  const body = await response.text().catch(() => "");
  let message = body.slice(0, 1000) || response.statusText || "provider request failed";
  try {
    const parsed = JSON.parse(body) as Record<string, unknown>;
    const err = parsed.error && typeof parsed.error === "object" ? parsed.error as Record<string, unknown> : parsed;
    message = String(err.message ?? err.type ?? message).slice(0, 1000);
  } catch { /* retain bounded text */ }
  return classifyProviderError(response.status, retryAfterMs(response.headers), message);
}
export function normalizeUsage(raw: unknown): ProviderUsage {
  const v = raw && typeof raw === "object" ? raw as Record<string, unknown> : {};
  const inputTokens = Number(v.promptTokenCount ?? v.prompt_tokens ?? v.input_tokens ?? 0);
  const outputTokens = Number(v.candidatesTokenCount ?? v.completion_tokens ?? v.output_tokens ?? 0);
  const totalTokens = Number(v.totalTokenCount ?? v.total_tokens ?? inputTokens + outputTokens);
  return {
    ...(Number.isFinite(inputTokens) && inputTokens > 0 ? { inputTokens } : {}),
    ...(Number.isFinite(outputTokens) && outputTokens > 0 ? { outputTokens } : {}),
    ...(Number.isFinite(totalTokens) && totalTokens > 0 ? { totalTokens } : {}),
  };
}
export function parseSseFrames(buffer: string): { frames: string[]; rest: string } {
  const parts = buffer.split(/\r?\n\r?\n/);
  return { frames: parts.slice(0, -1), rest: parts.at(-1) ?? "" };
}
export function emitSseFrame(frame: string, onEvent: (event: ProviderStreamEvent) => void): void {
  const data = frame.split(/\r?\n/).filter((line) => line.startsWith("data:")).map((line) => line.slice(5).trim()).join("\n");
  if (!data || data === "[DONE]") return;
  try {
    const parsed = JSON.parse(data) as Record<string, unknown>;
    const choices = Array.isArray(parsed.choices) ? parsed.choices as Record<string, unknown>[] : [];
    const delta = choices[0]?.delta && typeof choices[0].delta === "object" ? choices[0].delta as Record<string, unknown> : {};
    const text = typeof delta.content === "string" ? delta.content : "";
    if (text) onEvent({ type: "text_delta", text });
    const usage = normalizeUsage(parsed.usage);
    if (Object.keys(usage).length) onEvent({ type: "usage", usage });
  } catch { /* provider may send non-JSON control frames */ }
}
export function responseBase(provider: ProviderResponse["provider"], model: string, text: string, usage: ProviderUsage, raw: unknown): ProviderResponse {
  return { provider, model, text, toolCalls: [], usage, raw };
}
export function requestHasVision(request: ProviderRequest): boolean { return !!request.vision?.length; }
export async function fetchProvider(fetcher: typeof fetch, input: RequestInfo | URL, init: RequestInit = {}): Promise<Response> {
  if (init.signal?.aborted) {
    const timedOut = init.signal.reason instanceof DOMException && init.signal.reason.name === "TimeoutError";
    const error = new Error(timedOut ? "provider request timed out" : "request cancelled") as ProviderError;
    error.kind = timedOut ? "retryable" : "cancelled"; error.retryable = timedOut; throw error;
  }
  try { return await fetcher(input, init); } catch (cause) {
    if (init.signal?.aborted || (cause instanceof DOMException && cause.name === "AbortError")) {
      const timedOut = init.signal?.reason instanceof DOMException && init.signal.reason.name === "TimeoutError";
      const error = new Error(timedOut ? "provider request timed out" : "request cancelled") as ProviderError;
      error.kind = timedOut ? "retryable" : "cancelled"; error.retryable = timedOut; throw error;
    }
    const error = new Error("provider network request failed") as ProviderError;
    error.kind = "retryable"; error.retryable = true; error.cause = cause; throw error;
  }
}
export function isRetryableProviderError(value: unknown): boolean {
  if (value && typeof value === "object" && typeof (value as Record<string, unknown>).retryable === "boolean") {
    return (value as Record<string, unknown>).retryable === true;
  }
  const message = value instanceof Error ? value.message : String(value ?? "");
  const status = message.match(/(?:http_|status[=: ]+)(\d{3})/i);
  if (status) {
    const code = Number(status[1]);
    return code === 408 || code === 425 || code === 429 || code >= 500;
  }
  return /timeout|timed out|network|fetch failed|connection|temporarily unavailable/i.test(message);
}

