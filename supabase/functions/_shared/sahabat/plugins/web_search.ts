import { formatSseEvent } from "../sse.ts";

type NormalizedWebResult = {
  title: string;
  url: string;
  publishedDate: string;
  content: string;
  snippet: string;
  source: string;
};

function firstText(row: Record<string, unknown>, keys: string[], max: number): string {
  for (const key of keys) {
    const value = row[key];
    if (typeof value === "string" && value.trim()) return value.trim().slice(0, max);
  }
  return "";
}

export async function runSourcedWebSearch(o: {
  enabled: boolean; endpoint?: string; secret?: string; query: string; fetcher?: typeof fetch;
}) {
  const unavailable = (code: string) => ({ available: false, ok: false, code, results: [] as NormalizedWebResult[], citations: [], tainted: false });
  if (!o.enabled) return unavailable("web_search_disabled");
  if (!o.secret?.trim()) return unavailable("web_search_not_configured");
  let url: URL;
  try { url = new URL(o.endpoint || "https://s.jina.ai/"); } catch { return unavailable("web_search_not_configured"); }
  if (url.protocol !== "https:" || url.hostname !== "s.jina.ai") return unavailable("web_search_not_configured");

  try {
    const response = await (o.fetcher || fetch)(url, {
      method: "POST",
      headers: {
        authorization: "Bearer " + o.secret.trim(),
        "content-type": "application/json",
        accept: "application/json",
        "X-Respond-With": "no-content",
      },
      body: JSON.stringify({ q: o.query.slice(0, 500) }),
      signal: AbortSignal.timeout(12_000),
    });
    if (!response.ok) return unavailable("web_search_provider_error");
    const payload = await response.json().catch(() => null) as Record<string, unknown> | null;
    if (!payload) return unavailable("web_search_invalid_response");
    const rows = Array.isArray(payload.data) ? payload.data : Array.isArray(payload.results) ? payload.results : [];
    const results: NormalizedWebResult[] = rows.flatMap((item) => {
      if (!item || typeof item !== "object") return [];
      const row = item as Record<string, unknown>;
      const title = firstText(row, ["title", "name"], 500);
      const sourceUrl = firstText(row, ["url", "link"], 2048);
      if (!title || !/^https:\/\//i.test(sourceUrl)) return [];
      let hostname = "";
      try { hostname = new URL(sourceUrl).hostname; } catch { return []; }
      const publishedDate = firstText(row, ["publishedDate", "published_date", "date", "published_at", "timestamp"], 160);
      const description = firstText(row, ["description"], 2000);
      const content = firstText(row, ["content", "text", "body"], 8000) || description;
      const snippet = firstText(row, ["snippet", "description", "summary"], 2000) || content.slice(0, 1200);
      return [{ title, url: sourceUrl, publishedDate, content, snippet, source: hostname }];
    }).slice(0, 8);
    if (!results.length) return unavailable("web_search_empty_results");
    const citations = results.map((result) => ({
      title: result.title, url: result.url, publishedDate: result.publishedDate,
      snippet: result.snippet, source: result.source,
    }));
    return { available: true, ok: true, code: "ok", results, citations, tainted: true };
  } catch {
    return unavailable("web_search_provider_error");
  }
}

export function encodeWebSearchSourceEvents(
  encoder: TextEncoder,
  citations: Array<{ title: string; url: string; snippet?: string; source?: string }>,
  seqStart = 0,
): Uint8Array[] {
  return citations.slice(0, 8).map((citation, index) =>
    formatSseEvent(encoder, "source", {
      source: {
        title: citation.title, url: citation.url, snippet: citation.snippet || "",
        domain: citation.source || new URL(citation.url).hostname, tainted: true,
      },
      tainted: true,
    }, seqStart + index + 1)
  );
}
