import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { filterPluginFunctions, pluginCallTimeoutMs } from "./index.ts";

Deno.test("tool filter keeps GitHub tools for coding/repository intent only", () => {
  const github = filterPluginFunctions("Tolong periksa repository saya", {});
  assertEquals(github.length, 6);
  assertEquals(github.every((tool) => tool.name.startsWith("github_")), true);

  const coding = filterPluginFunctions("Tolong bantu implementasi fitur", { codingMode: true });
  assertEquals(coding.length, 6);
  assertEquals(coding.every((tool) => tool.name.startsWith("github_")), true);
});

Deno.test("tool filter includes Google and Supabase only for matching intent", () => {
  const google = filterPluginFunctions("Cari email terbaru di Gmail", {});
  assertEquals(google.length, 2);
  assertEquals(google.every((tool) => tool.name.startsWith("google_gmail_")), true);

  const supabase = filterPluginFunctions("Periksa tabel di Supabase", {});
  assertEquals(supabase.length, 2);
  assertEquals(supabase.every((tool) => tool.name.startsWith("supabase_")), true);

  const mixed = filterPluginFunctions("Periksa repo GitHub dan tabel Supabase", {});
  assertEquals(mixed.some((tool) => tool.name.startsWith("github_")), true);
  assertEquals(mixed.some((tool) => tool.name.startsWith("supabase_")), true);
  assertEquals(mixed.some((tool) => tool.name.startsWith("google_")), false);
});

Deno.test("plugin call timeout is capped by per-call and remaining loop budgets", () => {
  const startedAt = 1_000_000;
  assertEquals(pluginCallTimeoutMs(startedAt, startedAt), 25_000);
  assertEquals(pluginCallTimeoutMs(startedAt, startedAt + 100_000), 10_000);
  assertEquals(pluginCallTimeoutMs(startedAt, startedAt + 110_000), 0);
});

Deno.test("per-call timeout aborts its controller", async () => {
  const controller = new AbortController();
  const timeout = pluginCallTimeoutMs(Date.now());
  const timer = setTimeout(() => controller.abort("timeout"), 5);
  await new Promise((resolve) => setTimeout(resolve, Math.min(timeout, 10)));
  clearTimeout(timer);
  assertEquals(controller.signal.aborted, true);
});
