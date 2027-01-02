import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { runSourcedWebSearch } from "./web_search.ts";
import { formatGroundedSearchContext } from "./web_search_grounding.ts";

const fetchResults = async (rows: unknown[]) => runSourcedWebSearch({
  enabled: true, secret: "test", query: "berita",
  fetcher: async () => new Response(JSON.stringify({ data: rows }), { status: 200 }),
});

Deno.test("specific article replaces tag, homepage, Google News topics, and kanal index pages", async () => {
  const result = await fetchResults([
    { title: "Tag", url: "https://news.example/tag/politik", content: "index" },
    { title: "Home", url: "https://news.example/", content: "home" },
    { title: "Google News topics", url: "https://news.google.com/topics/CAAqJggKIiBDQkFTRWdvSUwyMHZNRFZ4ZERBU0FtVnVLQUFQAQ", content: "topic" },
    { title: "Kanal", url: "https://news.example/kanal/daerah", content: "kanal" },
    { title: "Artikel", url: "https://news.example/berita/peristiwa-spesifik", publishedTime: "2027-01-02", description: "Deskripsi fallback artikel" },
  ]);
  assertEquals(result.results.length, 1);
  assertEquals(result.results[0].title, "Artikel");
  assertEquals(result.results[0].publishedDate, "2027-01-02");
  assertEquals(result.results[0].content, "Deskripsi fallback artikel");
  assertEquals(result.citations.length, 1);
  assertEquals(result.citations[0].title, "Artikel");
});

Deno.test("index-only results never enter citations or grounded sources/context", async () => {
  const result = await fetchResults([
    { title: "Tag", url: "https://news.example/tag/politik", content: "index tag" },
    { title: "Home", url: "https://news.example/", content: "homepage" },
  ]);
  assertEquals(result.results.length, 2);
  assertEquals(result.citations.length, 0);
  const grounded = formatGroundedSearchContext("berita", result);
  assertEquals(grounded.ok, false);
  assertEquals(grounded.sources.length, 0);
  assertEquals(grounded.context, "");
});

Deno.test("grounding rejects tag, index, search, home, topics and kanal URLs", () => {
  const grounded = formatGroundedSearchContext("berita", {
    available: true,
    results: [
      { title: "Tag", url: "https://news.example/tag/politik", content: "tag" },
      { title: "Topic", url: "https://news.google.com/topics/test", content: "topic" },
      { title: "Kanal", url: "https://news.example/kanal/daerah", content: "kanal" },
      { title: "Search", url: "https://news.example/search?q=x", content: "search" },
      { title: "Article", url: "https://news.example/story/123", content: "article" },
    ],
  });
  assertEquals(grounded.sources.length, 1);
  assertStringIncludes(grounded.context, "Article");
});
