import type { LlmProvider, ProviderCapabilities, ProviderRequest, ProviderResponse, ProviderStreamEvent } from "./types.ts";
export abstract class BaseLlmProvider implements LlmProvider {
  abstract readonly kind: LlmProvider["kind"];
  readonly capabilities: ProviderCapabilities;
  protected constructor(capabilities: ProviderCapabilities) { this.capabilities = capabilities; }
  abstract generate(request: ProviderRequest, signal?: AbortSignal): Promise<ProviderResponse>;
  abstract stream(request: ProviderRequest, onEvent: (event: ProviderStreamEvent) => void, signal?: AbortSignal): Promise<ProviderResponse>;
  functionCalling(request: ProviderRequest, signal?: AbortSignal): Promise<ProviderResponse> {
    if (!this.capabilities.functionCalling) return Promise.reject(new Error("provider_function_calling_unsupported"));
    return this.generate(request, signal);
  }
  toolResults(request: ProviderRequest, results: ProviderRequest["toolResults"], signal?: AbortSignal): Promise<ProviderResponse> {
    return this.generate({ ...request, toolResults: results }, signal);
  }
  structuredOutput(request: ProviderRequest, schema: Record<string, unknown>, signal?: AbortSignal): Promise<ProviderResponse> {
    if (!this.capabilities.structuredOutput) return Promise.reject(new Error("provider_structured_output_unsupported"));
    return this.generate({ ...request, structuredOutput: schema }, signal);
  }
  vision(request: ProviderRequest, images: NonNullable<ProviderRequest["vision"]>, signal?: AbortSignal): Promise<ProviderResponse> {
    if (!this.capabilities.vision) return Promise.reject(new Error("provider_vision_unsupported"));
    return this.generate({ ...request, vision: images }, signal);
  }
}
export function assertReasoningCapability(request: ProviderRequest, capabilities: ProviderCapabilities): void {
  const mode = String(request.reasoning?.mode ?? "none");
  if (mode !== "none" && !capabilities.reasoningModes.includes(mode as ProviderCapabilities["reasoningModes"][number])) {
    throw new Error("provider_reasoning_mode_unsupported");
  }
}
