import { formatGroundedSearchContext, isTimeSensitiveWebQuery, runtimeWibContext } from "./web_search_grounding.ts";

function assertEqual(actual: unknown, expected: unknown): void {
  if (actual !== expected) throw new Error("Expected " + String(expected) + ", got " + String(actual));
}


Deno.test("current news and latest-information prompts require web search", () => {
  assertEqual(isTimeSensitiveWebQuery("Berita Indonesia hari ini"), true);
  assertEqual(isTimeSensitiveWebQuery("harga terbaru beras"), true);
  assertEqual(isTimeSensitiveWebQuery("perkembangan AI terkini"), true);
  assertEqual(isTimeSensitiveWebQuery("jelaskan fotosintesis"), false);
});

Deno.test("runtime date is injected in WIB and UTC", () => {
  const context = runtimeWibContext(new Date("2027-01-02T00:00:00.000Z"));
  assertEqual(context.includes("2027-01-02 07:00:00 WIB"), true);
  assertEqual(context.includes("2027-01-02T00:00:00.000Z"), true);
});

Deno.test("empty and failed searches fail closed without inventing sources", () => {
  const empty = formatGroundedSearchContext("berita hari ini", { available: true, results: [] });
  assertEqual(empty.ok, false);
  assertEqual(empty.reason, "web_search_empty_results");
  assertEqual(empty.sources.length, 0);
  const failed = formatGroundedSearchContext("berita hari ini", { available: false, code: "provider_error" });
  assertEqual(failed.ok, false);
  assertEqual(failed.reason, "provider_error");
  assertEqual(failed.context, "");
});

Deno.test("grounded context preserves exact source title, date, URL and snippets", () => {
  const result = formatGroundedSearchContext("berita hari ini", { available: true, results: [{
    title: "Judul asli", url: "https://news.example/article", publishedDate: "2027-01-02",
    snippet: "Cuplikan asli", content: "Isi sumber asli",
  }] });
  assertEqual(result.ok, true);
  assertEqual(result.context.includes("Judul: Judul asli"), true);
  assertEqual(result.context.includes("Tanggal publikasi: 2027-01-02"), true);
  assertEqual(result.context.includes("URL: https://news.example/article"), true);
  assertEqual(result.context.includes("Cuplikan: Cuplikan asli"), true);
  assertEqual(result.context.includes("URL artikel atau halaman spesifik"), true);
  assertEqual(result.context.includes("homepage"), true);
});
