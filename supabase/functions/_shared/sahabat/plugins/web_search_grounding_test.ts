import { assertEquals } from "jsr:@std/assert@1";
import { formatGroundedSearchContext, isTimeSensitiveWebQuery, runtimeWibContext } from "./web_search_grounding.ts";

Deno.test("current news and latest-information prompts require web search", () => {
  assertEquals(isTimeSensitiveWebQuery("Berita Indonesia hari ini"), true);
  assertEquals(isTimeSensitiveWebQuery("harga terbaru beras"), true);
  assertEquals(isTimeSensitiveWebQuery("perkembangan AI terkini"), true);
  assertEquals(isTimeSensitiveWebQuery("jelaskan fotosintesis"), false);
});

Deno.test("runtime date is injected in WIB and UTC", () => {
  const context = runtimeWibContext(new Date("2027-01-02T00:00:00.000Z"));
  assertEquals(context.includes("2027-01-02 07:00:00 WIB"), true);
  assertEquals(context.includes("2027-01-02T00:00:00.000Z"), true);
});

Deno.test("empty and failed searches fail closed without inventing sources", () => {
  const empty = formatGroundedSearchContext("berita hari ini", { available: true, results: [] });
  assertEquals(empty.ok, false);
  assertEquals(empty.reason, "web_search_empty_results");
  assertEquals(empty.sources.length, 0);
  const failed = formatGroundedSearchContext("berita hari ini", { available: false, code: "provider_error" });
  assertEquals(failed.ok, false);
  assertEquals(failed.reason, "provider_error");
  assertEquals(failed.context, "");
});

Deno.test("grounded context preserves exact source title, date, URL and snippets", () => {
  const result = formatGroundedSearchContext("berita hari ini", { available: true, results: [{
    title: "Judul asli", url: "https://news.example/article", publishedDate: "2027-01-02",
    snippet: "Cuplikan asli", content: "Isi sumber asli",
  }] });
  assertEquals(result.ok, true);
  assertEquals(result.context.includes("Judul: Judul asli"), true);
  assertEquals(result.context.includes("Tanggal publikasi: 2027-01-02"), true);
  assertEquals(result.context.includes("URL: https://news.example/article"), true);
  assertEquals(result.context.includes("Cuplikan: Cuplikan asli"), true);
});
