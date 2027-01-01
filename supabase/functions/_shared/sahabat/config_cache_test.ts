import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { clearSahabatRuntimeCache, defaultSahabatRuntimeSnapshot, getSahabatRuntimeSnapshot } from "./config_cache.ts";

Deno.test("runtime snapshot reads all RPC sections and caches per client", async () => {
  let calls = 0;
  const client = { rpc: async () => {
    calls++;
    return { data: { control_plane: { agent_max_steps: 4 }, chat_config: { enabled: true }, models: [{ model_id: "gemini-test" }], health: [{ model_id: "gemini-test", circuit_state: "closed" }], plugins: [{ provider: "github", enabled: true }] }, error: null };
  } };
  clearSahabatRuntimeCache(client);
  const first = await getSahabatRuntimeSnapshot(client, 30_000);
  const second = await getSahabatRuntimeSnapshot(client, 30_000);
  assertEquals(first.control_plane.agent_max_steps, 4);
  assertEquals(first.chat_config.enabled, true);
  assertEquals(first.models.length, 1);
  assertEquals(first.health.length, 1);
  assertEquals(first.plugins.length, 1);
  assertEquals(second.loadedAt, first.loadedAt);
  assertEquals(calls, 1);
});

Deno.test("runtime cache is isolated by client instance", async () => {
  const makeClient = (steps: number) => ({ rpc: async () => ({ data: { control_plane: { agent_max_steps: steps } }, error: null }) });
  const a = makeClient(3);
  const b = makeClient(9);
  clearSahabatRuntimeCache(a);
  clearSahabatRuntimeCache(b);
  assertEquals((await getSahabatRuntimeSnapshot(a)).control_plane.agent_max_steps, 3);
  assertEquals((await getSahabatRuntimeSnapshot(b)).control_plane.agent_max_steps, 9);
});

Deno.test("cold RPC failure returns conservative defaults without throwing", async () => {
  const client = { rpc: async () => ({ data: null, error: { code: "XX000", message: "redacted" } }) };
  clearSahabatRuntimeCache(client);
  const snapshot = await getSahabatRuntimeSnapshot(client);
  assertEquals(snapshot.degraded, true);
  assertEquals(snapshot.control_plane.allow_client_auto_approve, false);
  assertEquals(snapshot.control_plane.allow_mutations, false);
  assertEquals(snapshot.models.length, 0);
  const defaults = defaultSahabatRuntimeSnapshot();
  assertEquals(defaults.control_plane.context_strategy, "sliding_token_budget");
});

Deno.test("failed refresh returns stale snapshot marked degraded", async () => {
  let fail = false;
  const client = { rpc: async () => fail
    ? { data: null, error: { code: "08006" } }
    : { data: { control_plane: { agent_max_steps: 5 } }, error: null } };
  clearSahabatRuntimeCache(client);
  const good = await getSahabatRuntimeSnapshot(client, 0);
  fail = true;
  const stale = await getSahabatRuntimeSnapshot(client, 0);
  assertEquals(good.control_plane.agent_max_steps, 5);
  assertEquals(stale.control_plane.agent_max_steps, 5);
  assertEquals(stale.degraded, true);
});

Deno.test("runtime snapshot RPC timeout falls back without hanging", async () => {
  const client = { rpc: () => new Promise<{ data: unknown; error: null }>(() => {}) };
  clearSahabatRuntimeCache(client);
  const started = Date.now();
  const snapshot = await getSahabatRuntimeSnapshot(client, 0, 250);
  assertEquals(snapshot.degraded, true);
  assertEquals(Date.now() - started < 2_000, true);
});

Deno.test("runtime cache returns isolated deep clones", async () => {
  const client = { rpc: async () => ({ data: { control_plane: { agent_max_steps: 7 }, models: [{ model_id: "gemini-a", metadata: { safe: true } }] }, error: null }) };
  clearSahabatRuntimeCache(client);
  const first = await getSahabatRuntimeSnapshot(client);
  first.control_plane.agent_max_steps = 1;
  first.models[0].metadata = { safe: false };
  const second = await getSahabatRuntimeSnapshot(client);
  assertEquals(second.control_plane.agent_max_steps, 7);
  assertEquals((second.models[0].metadata as Record<string, unknown>).safe, true);
});
