import { selectToolsForTurn } from "./plugins/registry.ts";
import type { LlmProvider, ProviderRequest, ProviderResponse } from "./providers/types.ts";

interface EvalCase { id: string; prompt: string; provider: string; expectedTool: string; rubric: (result: ProviderResponse) => boolean; }
const CASES: EvalCase[] = [
  { id: "github-read", prompt: "Baca README repository owner/project", provider: "github", expectedTool: "github_read_file", rubric: (r) => r.toolCalls.some((c) => c.name === "github_read_file") },
  { id: "calendar-read", prompt: "Tampilkan agenda kalender saya", provider: "google_calendar", expectedTool: "google_calendar_list_events", rubric: (r) => r.toolCalls.some((c) => c.name === "google_calendar_list_events") },
  { id: "supabase-read", prompt: "Lihat daftar tabel database Supabase saya", provider: "supabase", expectedTool: "supabase_list_tables", rubric: (r) => r.toolCalls.some((c) => c.name === "supabase_list_tables") },
];
class DeterministicMockProvider implements LlmProvider {
  readonly kind = "google_gemini" as const;
  readonly capabilities = { streaming: true, functionCalling: true, structuredOutput: true, vision: true, reasoningModes: ["none"] as Array<"none"> };
  constructor(private readonly expectedTool: string) {}
  async generate(_request: ProviderRequest): Promise<ProviderResponse> {
    const started = performance.now();
    await Promise.resolve();
    return { provider: this.kind, model: "mock-deterministic-v1", text: "mock evaluation", toolCalls: [{ id: "mock-call", name: this.expectedTool, arguments: {} }], usage: { inputTokens: 32, outputTokens: 8, totalTokens: 40 }, reasoningMetadata: { latencyMs: performance.now() - started } };
  }
  async stream(request: ProviderRequest, onEvent: Parameters<LlmProvider["stream"]>[1]): Promise<ProviderResponse> { const result = await this.generate(request); onEvent({ type: "tool_call", toolCall: result.toolCalls[0] }); onEvent({ type: "done" }); return result; }
  functionCalling(request: ProviderRequest) { return this.generate(request); }
  toolResults(request: ProviderRequest) { return this.generate(request); }
  structuredOutput(request: ProviderRequest) { return this.generate(request); }
  vision(request: ProviderRequest) { return this.generate(request); }
}
export async function runSahabatEvaluation(): Promise<Record<string, unknown>> {
  const access = {
    github: { connected: true, enabled: true, accountOwned: true, scopes: ["repo"], requiredScopes: [], allowMutations: false },
    google_calendar: { connected: true, enabled: true, accountOwned: true, scopes: ["https://www.googleapis.com/auth/calendar.readonly"], requiredScopes: [], allowMutations: false },
    supabase: { connected: true, enabled: true, accountOwned: true, scopes: ["database:read"], requiredScopes: [], allowMutations: false },
  };
  const results = [];
  for (const test of CASES) {
    const started = performance.now();
    const allowed = selectToolsForTurn(test.prompt, { providerAccess: access, allowWriteTools: false });
    const selected = allowed.some((tool) => tool.name === test.expectedTool);
    const provider = new DeterministicMockProvider(test.expectedTool);
    const response = await provider.generate({ model: "mock-deterministic-v1", messages: [{ role: "user", content: test.prompt }] });
    results.push({
      id: test.id, expectedTool: test.expectedTool, selectedToolAvailable: selected,
      taskSuccess: test.rubric(response), latencyMs: Math.round((performance.now() - started) * 100) / 100,
      inputTokens: response.usage.inputTokens, outputTokens: response.usage.outputTokens,
      accuracy: selected && test.rubric(response) ? 1 : 0,
      mode: "deterministic_mock",
    });
  }
  const passed = results.filter((r) => r.accuracy === 1).length;
  return { mode: "deterministic_mock_only", cases: results.length, passed, failed: results.length - passed, accuracy: passed / results.length, results, liveProviderBenchmarks: "not_run_no_provider_secrets" };
}
if (import.meta.main) console.log(JSON.stringify(await runSahabatEvaluation(), null, 2));
