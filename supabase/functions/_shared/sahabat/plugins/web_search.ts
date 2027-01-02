import { formatSseEvent } from "../sse.ts";

export type NormalizedWebResult = {
  title: string;
  url: string;
  publishedDate: string;
  content: string;
  snippet: string;
  source: string;
  isIndexPage: boolean;
};

type WebSearchDiagnostics = {
  status: number | null;
  rawCount: number;
  validCount: number;
  droppedCount: number;
};

export function isIndexPageUrl(value: string): boolean {
  try {
    const path = new URL(value).pathname.toLowerCase().replace(/\\/+$/, "");
    return path === "" || path === "/home" || /\\/(tag|tags|topik|topic|topics|indeks|index|category|kategori|search|kanal)(\\/|$)/.test(path);
  } catch { return false; }
}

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
  const unavailable = (code: string, diagnostics: WebSearchDiagnostics = {
    status: null, rawCount: 0, validCount: 0, droppedCount: 0,
  }) => ({
    available: false, ok: false, code,
    results: [] as NormalizedWebResult[], citations: [], tainted: false,
    ...diagnostics,
  });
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
        "X-Retain-Images": "none",
      },
      body: JSON.stringify({ q: o.query.slice(0, 500) }),
      signal: AbortSignal.timeout(20_000),
    });
    const emptyDiagnostics: WebSearchDiagnostics = {
      status: response.status, rawCount: 0, validCount: 0, droppedCount: 0,
    };
    if (!response.ok) return unavailable("web_search_provider_error", emptyDiagnostics);
    const payload = await response.json().catch(() => null) as Record<string, unknown> | null;
    if (!payload) return unavailable("web_search_invalid_response", emptyDiagnostics);
    const rows = Array.isArray(payload.data) ? payload.data : Array.isArray(payload.results) ? payload.results : [];
    const normalized: NormalizedWebResult[] = rows.flatMap((item) => {
      if (!item || typeof item !== "object") return [];
      const row = item as Record<string, unknown>;
      const title = firstText(row, ["title", "name"], 500);
      const sourceUrl = firstText(row, ["url", "link"], 2048);
      if (!title || !/^https:\/\//i.test(sourceUrl)) return [];
      let hostname = "";
      try { hostname = new URL(sourceUrl).hostname; } catch { return []; }
      const publishedDate = firstText(row, ["publishedDate", "published_date", "publishedTime", "date", "published_at", "timestamp"], 160);
      const description = firstText(row, ["description"], 2000);
      const content = firstText(row, ["content", "text", "body"], 2500) || description;
      const snippet = firstText(row, ["snippet", "description", "summary"], 2000) || content.slice(0, 1200);
      return [{ title, url: sourceUrl, publishedDate, content, snippet, source: hostname, isIndexPage: isIndexPageUrl(sourceUrl) }];
    });
    const articles = normalized.filter((item) => !item.isIndexPage);
    const results = (articles.length ? articles : normalized).slice(0, 8);
    const diagnostics: WebSearchDiagnostics = {
      status: response.status,
      rawCount: rows.length,
      validCount: normalized.length,
      droppedCount: Math.max(0, rows.length - normalized.length),
    };
    if (!results.length) return unavailable("web_search_empty_results", diagnostics);
    const citations = results.filter((result) => !result.isIndexPage).map((result) => ({
      title: result.title, url: result.url, publishedDate: result.publishedDate,
      snippet: result.snippet, source: result.source,
    }));
    return { available: true, ok: true, code: "ok", results, citations, tainted: true, ...diagnostics };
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
