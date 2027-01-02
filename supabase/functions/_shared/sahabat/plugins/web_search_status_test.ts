import { assertEquals } from "jsr:@std/assert@1";
import { buildWebSearchStatus } from "./web_search_status.ts";

Deno.test("Web Search status recognizes JINA_API_KEY", () => {
  const status = buildWebSearchStatus(true, "jina-secret", undefined);
  assertEquals(status.available, true);
  assertEquals(status.connected, true);
  assertEquals(status.configured, true);
  assertEquals(status.status, "Aktif / Terhubung");
  assertEquals(status.code, "ok");
});

Deno.test("Web Search status reports a missing registry row separately", () => {
  const status = buildWebSearchStatus(null, "jina-secret");
  assertEquals(status.available, false);
  assertEquals(status.enabled, false);
  assertEquals(status.status, "Belum terdaftar di plugin_registry");
  assertEquals(status.code, "web_search_registry_missing");
});

Deno.test("Web Search status keeps legacy API key as fallback", () => {
  const status = buildWebSearchStatus(true, undefined, "legacy-secret");
  assertEquals(status.available, true);
  assertEquals(status.configured, true);
});

Deno.test("Web Search status reports disabled registry separately from missing secrets", () => {
  const disabled = buildWebSearchStatus(false, "jina-secret");
  assertEquals(disabled.available, false);
  assertEquals(disabled.status, "Nonaktif di server");
  assertEquals(disabled.code, "web_search_disabled");

  const missing = buildWebSearchStatus(true, undefined, undefined);
  assertEquals(missing.available, false);
  assertEquals(missing.status, "Secret pencarian belum dikonfigurasi di server");
  assertEquals(missing.code, "web_search_not_configured");
});
