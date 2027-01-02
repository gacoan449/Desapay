import { assertEquals } from "jsr:@std/assert@1";
import { isWebSearchConfigured, loadToolProviderAccess } from "./access.ts";
import { resolveToolProviderAccess } from "./access_resolver.ts";
import { selectToolsForTurn } from "./registry.ts";

function fakeDb(integrations: Record<string, unknown>, registry: Record<string, unknown>) {
  return {
    from(table: string) {
      return {
        select() {
          return {
            eq: async () => table === "user_integrations" ? integrations : { data: [], error: null },
            in: async () => table === "plugin_registry" ? registry : { data: [], error: null },
          };
        },
      };
    },
  };
}

Deno.test("Web Search readiness accepts JINA_API_KEY without endpoint or legacy key", () => {
  const configured = isWebSearchConfigured("jina-test-key", undefined);
  assertEquals(configured, true);
  assertEquals(isWebSearchConfigured(undefined, undefined), false);
  const access = resolveToolProviderAccess([], [{ provider: "web_search", enabled: true, allow_mutations: false }], null, {}, configured);
  assertEquals(access.web_search?.connected, true);
  assertEquals(access.web_search?.unavailableReason, undefined);
  const offered = selectToolsForTurn("latest news", { providerAccess: access });
  assertEquals(offered.some((tool) => tool.name === "web_search"), true);
});

Deno.test("Supabase status is queried only after the caller-owned connection exists", async () => {
  const originalFetch = globalThis.fetch;
  const actions: string[] = [];
  try {
    globalThis.fetch = async (_input, init) => {
      const action = (JSON.parse(String(init?.body)) as { action: string }).action;
      actions.push(action);
      return Response.json(action === "connection_exists"
        ? { connected: false }
        : { connected: true, project_ref: "abcdefghijklmnopqrst", scope_verified: true, database_read: true, granted_scopes: ["database:read"] });
    };
    const db = fakeDb({ data: [], error: null }, { data: [
      { provider: "supabase_user", enabled: true, allow_mutations: false, required_scopes: [] },
    ], error: null });
    const disconnected = await loadToolProviderAccess(db, "firebase-uid", "Bearer test", "https://project.supabase.co");
    assertEquals(actions, ["connection_exists"]);
    assertEquals(disconnected.supabase?.verificationStatus, "not_connected");

    actions.length = 0;
    globalThis.fetch = async (_input, init) => {
      const action = (JSON.parse(String(init?.body)) as { action: string }).action;
      actions.push(action);
      return Response.json(action === "connection_exists"
        ? { connected: true }
        : { connected: true, project_ref: "abcdefghijklmnopqrst", scope_verified: true, database_read: true, granted_scopes: ["database:read"] });
    };
    const connected = await loadToolProviderAccess(db, "firebase-uid", "Bearer test", "https://project.supabase.co");
    assertEquals(actions, ["connection_exists", "status"]);
    assertEquals(connected.supabase?.connected, true);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test("database lookup errors are surfaced as verification_failed, not disconnected", async () => {
  const db = fakeDb({ data: [], error: { code: "XX000", message: "private database detail" } }, {
    data: [{ provider: "github", enabled: true, allow_mutations: true, required_scopes: [] }], error: null,
  });
  const access = await loadToolProviderAccess(db, "firebase-uid", "Bearer test", "https://project.supabase.co");
  assertEquals(access.github?.verificationStatus, "verification_failed");
  assertEquals(access.github?.unavailableReason, "verification_failed");
});
