import { GeminiProvider } from "./gemini.ts";
import { OpenAIProvider } from "./openai.ts";
import { AnthropicProvider } from "./anthropic.ts";
import type { LlmProvider, ProviderKind } from "./types.ts";
export interface ModelRegistryEntry {
  model_id: string; provider: string; enabled?: boolean; supports_stream?: boolean;
  supports_tools?: boolean; supports_vision?: boolean; reasoning_mode?: string; max_output_tokens_cap?: number | null;
  priority?: number;
}
export interface ProviderSecrets { geminiApiKey?: string; openaiApiKey?: string; anthropicApiKey?: string; }
export function providerForModel(model: ModelRegistryEntry, secrets: ProviderSecrets, fetcher: typeof fetch = fetch): LlmProvider | null {
  if (model.enabled === false) return null;
  const provider = model.provider as ProviderKind;
  if (provider === "google_gemini" && secrets.geminiApiKey) return new GeminiProvider(secrets.geminiApiKey, fetcher);
  if (provider === "openai" && secrets.openaiApiKey) return new OpenAIProvider(secrets.openaiApiKey, fetcher);
  if (provider === "anthropic" && secrets.anthropicApiKey) return new AnthropicProvider(secrets.anthropicApiKey, fetcher);
  return null;
}
export function capabilitiesForRegistry(provider: LlmProvider, model: ModelRegistryEntry) {
  return {
    ...provider.capabilities,
    streaming: model.supports_stream === true && provider.capabilities.streaming,
    functionCalling: model.supports_tools === true && provider.capabilities.functionCalling,
    vision: model.supports_vision === true && provider.capabilities.vision,
    reasoningModes: model.reasoning_mode === "none" ? ["none"] as const : provider.capabilities.reasoningModes,
  };
}
