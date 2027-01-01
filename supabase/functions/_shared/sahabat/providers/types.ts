export type ProviderKind = "google_gemini" | "openai" | "anthropic";
export type ProviderErrorKind = "retryable" | "auth" | "bad_request" | "rate_limit" | "cancelled" | "unknown";
export interface ProviderCapabilities {
  streaming: boolean; functionCalling: boolean; structuredOutput: boolean; vision: boolean;
  reasoningModes: Array<"none" | "thinking_budget" | "thinking_level" | "effort">;
}
export interface ProviderToolCall { id: string; name: string; arguments: Record<string, unknown>; }
export interface ProviderMessage { role: "system" | "user" | "assistant" | "tool"; content: string; toolCallId?: string; }
export interface ProviderRequest {
  model: string; messages: ProviderMessage[]; system?: string; tools?: Array<Record<string, unknown>>;
  toolResults?: Array<{ id: string; name?: string; result: unknown }>;
  maxOutputTokens?: number; temperature?: number; reasoning?: Record<string, unknown>;
  structuredOutput?: Record<string, unknown>; vision?: Array<{ mimeType: string; data: string }>;
}
export interface ProviderUsage { inputTokens?: number; outputTokens?: number; totalTokens?: number; }
export interface ProviderResponse {
  provider: ProviderKind; model: string; text: string; toolCalls: ProviderToolCall[];
  usage: ProviderUsage; reasoningMetadata?: Record<string, unknown>; raw?: unknown;
}
export interface ProviderStreamEvent {
  type: "text_delta" | "tool_call" | "usage" | "done";
  text?: string; toolCall?: ProviderToolCall; usage?: ProviderUsage;
}
export interface ProviderError extends Error {
  kind: ProviderErrorKind; status?: number; retryAfterMs?: number; retryable: boolean;
}
export interface LlmProvider {
  readonly kind: ProviderKind;
  readonly capabilities: ProviderCapabilities;
  generate(request: ProviderRequest, signal?: AbortSignal): Promise<ProviderResponse>;
  stream(request: ProviderRequest, onEvent: (event: ProviderStreamEvent) => void, signal?: AbortSignal): Promise<ProviderResponse>;
  functionCalling(request: ProviderRequest, signal?: AbortSignal): Promise<ProviderResponse>;
  toolResults(request: ProviderRequest, results: ProviderRequest["toolResults"], signal?: AbortSignal): Promise<ProviderResponse>;
  structuredOutput(request: ProviderRequest, schema: Record<string, unknown>, signal?: AbortSignal): Promise<ProviderResponse>;
  vision(request: ProviderRequest, images: NonNullable<ProviderRequest["vision"]>, signal?: AbortSignal): Promise<ProviderResponse>;
}
