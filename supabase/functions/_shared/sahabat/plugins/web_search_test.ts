import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { runSourcedWebSearch, encodeWebSearchSourceEvents } from "./web_search.ts";
Deno.test("web search disabled is honest and empty", async () => {
  const r = await runSourcedWebSearch({ enabled: false, query: "x" });
  assertEquals(r.code, "web_search_disabled");
  assertEquals(r.results.length, 0);
});
Deno.test("web search mock returns citations and external taint", async () => {
  const f = async () => new Response('{"results":[{"title":"T","url":"https://example.org/a","snippet":"S"}]}');
  const r = await runSourcedWebSearch({ enabled: true, endpoint: "https://s.jina.ai/", secret: "mock", query: "x", fetcher: f as typeof fetch });
  assertEquals(r.citations.length, 1);
  assertEquals(r.tainted, true);
});
Deno.test("Jina description is retained as content and snippet when content is empty", async () => {
  let acceptHeader = "";
  const f: typeof fetch = async (_input, init) => {
    acceptHeader = new Headers(init?.headers).get("accept") || "";
    return Response.json({ data: [{
      title: "Jina result",
      url: "https://example.org/article",
      description: "Verified description excerpt",
      content: "",
    }] });
  };
  const r = await runSourcedWebSearch({ enabled: true, secret: "mock", query: "latest news", fetcher: f });
  assertEquals(acceptHeader, "application/json");
  assertEquals(r.results.length, 1);
  assertEquals(r.results[0].content, "Verified description excerpt");
  assertEquals(r.results[0].snippet, "Verified description excerpt");
});
Deno.test("web search missing server secret is unavailable", async () => {
  const r = await runSourcedWebSearch({ enabled: true, endpoint: "https://s.jina.ai/", query: "x" });
  assertEquals(r.code, "web_search_not_configured");
});
Deno.test("source citations are emitted using SSE v2 source event", () => {
  const b = encodeWebSearchSourceEvents(new TextEncoder(), [{ title: "T", url: "https://example.org/a" }], 4);
  const s = new TextDecoder().decode(b[0]);
  assertEquals(s.includes("event: source"), true);
  assertEquals(s.includes('"schema_version":2'), true);
  assertEquals(s.includes('"tainted":true'), true);
});
