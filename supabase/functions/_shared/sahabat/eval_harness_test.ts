import { assertEquals } from "jsr:@std/assert@1";
import { runSahabatEvaluation } from "./eval_harness.ts";
Deno.test("Sahabat deterministic evaluation harness reports measured mock results", async () => {
  const result = await runSahabatEvaluation();
  assertEquals(result.mode, "deterministic_mock_only");
  assertEquals(result.cases, 3);
  assertEquals(result.passed, 3);
  assertEquals(result.failed, 0);
  assertEquals(result.liveProviderBenchmarks, "not_run_no_provider_secrets");
});
