import { createAdminClient } from "../_shared/admin_client.ts";
import { firebaseUidFromVerifiedRequest } from "../_shared/firebase_uid.ts";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};

const MAX_SINGLE_MESSAGE_CHARS = 4000;
const DEFAULT_OUTPUT_TOKENS = 1024;
const MAX_OUTPUT_TOKENS_CAP = 8192;
const MAX_ATTACHMENTS = 3;
const MAX_ATTACHMENT_BASE64 = 4_200_000;
const MAX_TEXT_ATTACHMENT_CHARS = 120_000;
const ALLOWED_MIME = new Set(["image/jpeg", "image/png", "image/webp", "application/pdf", "text/plain", "text/markdown", "text/csv"]);
const MAX_HISTORY_HARD_CAP = 12;

const TONE_ADDONS: Record<string, string> = {
  santai: "Gaya bahasa: santai, hangat, akrab, seperti teman dekat yang sopan.",
  seimbang: "Gaya bahasa: ramah, jelas, rapi, dan tetap terasa manusiawi.",
  solutif: "Gaya bahasa: ringkas, fokus solusi praktis dalam poin pendek bila perlu.",
};

const BASE_SYSTEM_INSTRUCTION =
  "Kamu adalah 'Sahabat DesaPay', teman ngobrol, curhat, dan asisten harian yang ramah, hangat, empatik, dan asik di aplikasi DesaPay. " +
  "Gunakan bahasa Indonesia santai yang sopan. Jawab inti pertanyaan lebih dulu dan nyaman dibaca di layar HP. Sesuaikan panjang jawaban dengan kebutuhan: singkat untuk obrolan, lengkap untuk pertanyaan yang butuh penjelasan. " +
  "Jika pengguna bertanya tentang cara isi saldo, transaksi PPOB (pulsa, data, token PLN, PDAM, BPJS, e-wallet), " +
  "atau belanja sayur/sembako di Belanjaku, bantu arahkan dengan ramah ke menu terkait. " +
  "Jangan pernah meminta PIN, OTP, password, atau data kartu pribadi pengguna.";

const QUOTA_EXHAUSTED_MESSAGE =
  "Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!";

interface ClientHistoryItem {
  role: "user" | "assistant";
  content: string;
}

interface ActionSuggestion {
  label: string;
  target: "wallet" | "ppob" | "belanjaku" | "cs" | "history";
}

function configuredFreeTierModels(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const tier = raw.find((item) => item && typeof item === "object" &&
    String((item as Record<string, unknown>).id ?? "").trim().toLowerCase() === "gratis" &&
    (item as Record<string, unknown>).paid !== true) as Record<string, unknown> | undefined;
  if (!tier || !Array.isArray(tier.models)) return [];
  const ids = tier.models.flatMap((item) => {
    if (!item || typeof item !== "object") return [];
    const id = (item as Record<string, unknown>).id;
    return typeof id === "string" && id.trim() ? [id.trim().slice(0, 80)] : [];
  });
  return [...new Set(ids)];
}

function estimateTokens(text: string): number {
  return Math.max(1, Math.ceil(text.length / 4));
}

function detectActionSuggestion(text: string): ActionSuggestion | undefined {
  const lower = text.toLowerCase();
  if (/(top\s?up|isi\s?saldo|tarik\s?saldo|penarikan|dompet)/.test(lower)) {
    return { label: "Buka Dompet", target: "wallet" };
  }
  if (/(pulsa|kuota|paket data|pln|token|listrik|pdam|bpjs|ppob|e-?wallet|gopay|dana|ovo)/.test(lower)) {
    return { label: "Buka Layanan PPOB", target: "ppob" };
  }
  if (/(belanjaku|sayur|sembako|masak|bumbu|beras|telur|kurir|cod)/.test(lower)) {
    return { label: "Buka Belanjaku", target: "belanjaku" };
  }
  if (/(keluhan|kendala|gagal|refund|komplain|cs|bantuan)/.test(lower)) {
    return { label: "Hubungi CS DesaPay", target: "cs" };
  }
  return undefined;
}

function sanitizeHistory(raw: unknown, maxMessages: number): ClientHistoryItem[] {
  if (!Array.isArray(raw)) return [];
  const cap = Math.min(Math.max(maxMessages, 1), MAX_HISTORY_HARD_CAP);
  const cleaned: ClientHistoryItem[] = [];
  for (const item of raw) {
    if (!item || typeof item !== "object") continue;
    const rec = item as Record<string, unknown>;
    const role = rec.role === "assistant" || rec.role === "model" ? "assistant" : "user";
    const raw_ = rec.content ?? rec.text;
    const content = typeof raw_ === "string" ? raw_.trim().slice(0, MAX_SINGLE_MESSAGE_CHARS) : "";
    if (!content) continue;
    cleaned.push({ role, content });
  }
  return cleaned.slice(-cap);
}

type GeminiPart =
  | { text: string }
  | { inline_data: { mime_type: string; data: string } };

function parseAttachmentParts(raw: unknown): GeminiPart[] | null {
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw) || raw.length > MAX_ATTACHMENTS) return null;
  const parts: GeminiPart[] = [];
  for (const item of raw) {
    if (!item || typeof item !== "object") return null;
    const rec = item as Record<string, unknown>;
    const mimeType = typeof rec.mimeType === "string" ? rec.mimeType : "";
    const dataBase64 = typeof rec.dataBase64 === "string" ? rec.dataBase64 : "";
    if (!ALLOWED_MIME.has(mimeType) || !dataBase64 || dataBase64.length > MAX_ATTACHMENT_BASE64) return null;
    if (!/^[A-Za-z0-9+/]+={0,2}$/.test(dataBase64) || dataBase64.length % 4 !== 0) return null;
    if (mimeType.startsWith("text/")) {
      try {
        const decoded = new TextDecoder("utf-8", { fatal: true }).decode(
          Uint8Array.from(atob(dataBase64), (char) => char.charCodeAt(0)),
        );
        if (!decoded.trim() || decoded.length > MAX_TEXT_ATTACHMENT_CHARS) return null;
        const name = typeof rec.name === "string" ? rec.name.slice(0, 120) : "lampiran";
        parts.push({ text: "[Isi lampiran " + name + "]\n" + decoded });
      } catch {
        return null;
      }
    } else {
      parts.push({ inline_data: { mime_type: mimeType, data: dataBase64 } });
    }
  }
  return parts;
}

interface GeminiStreamResult {
  ok: boolean;
  status: number;
  detail?: string;
  text: string;
}

async function requestGeminiStream(opts: {
  apiKey: string;
  model: string;
  systemInstruction: string;
  history: ClientHistoryItem[];
  message: string;
  attachments: GeminiPart[];
  maxOutputTokens: number;
  signal: AbortSignal;
}): Promise<Response> {
  const contents = [
    ...opts.history.map((m) => ({
      role: m.role === "assistant" ? "model" : "user",
      parts: [{ text: m.content }],
    })),
    { role: "user", parts: [{ text: opts.message }, ...opts.attachments] },
  ];
  const endpoint = "https://generativelanguage.googleapis.com/v1beta/models/" +
    encodeURIComponent(opts.model) + ":streamGenerateContent?alt=sse";
  return await fetch(endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json", "x-goog-api-key": opts.apiKey },
    body: JSON.stringify({
      system_instruction: { parts: [{ text: opts.systemInstruction }] },
      contents,
      generationConfig: { maxOutputTokens: opts.maxOutputTokens, temperature: 0.8, topP: 0.9 },
    }),
    signal: opts.signal,
  });
}

async function readGeminiSse(
  response: Response,
  onText: (delta: string) => void,
): Promise<GeminiStreamResult> {
  if (!response.ok) {
    const detail = await response.text().catch(() => "");
    return { ok: false, status: response.status, detail: detail.slice(0, 240), text: "" };
  }
  if (!response.body) return { ok: false, status: 502, detail: "empty_stream_body", text: "" };
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";
  let fullText = "";
  let providerStreamError = "";
  const consumeEvent = (event: string) => {
    const data = event.split("\n").filter((line) => line.startsWith("data:")).map((line) => line.slice(5).trim()).join("\n");
    if (!data || data === "[DONE]") return;
    let parsed: any;
    try { parsed = JSON.parse(data); } catch { return; }
    if (parsed?.error && typeof parsed.error === "object") {
      const providerError = parsed.error as Record<string, unknown>;
      const providerStatus = typeof providerError.status === "string" ? providerError.status.slice(0, 80) : "";
      const providerCode = typeof providerError.code === "number" ? String(providerError.code) : "";
      providerStreamError = [providerStatus, providerCode].filter(Boolean).join(":") || "unspecified";
      return;
    }
    const parts = parsed?.candidates?.[0]?.content?.parts;
    if (!Array.isArray(parts)) return;
    for (const part of parts) {
      if (part?.thought === true || typeof part?.text !== "string" || !part.text) continue;
      fullText += part.text;
      onText(part.text);
    }
  };
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      buffer += decoder.decode(value, { stream: true }).replace(/\r\n/g, "\n");
      let boundary = buffer.indexOf("\n\n");
      while (boundary >= 0) {
        consumeEvent(buffer.slice(0, boundary));
        buffer = buffer.slice(boundary + 2);
        boundary = buffer.indexOf("\n\n");
      }
    }
    buffer += decoder.decode();
    if (buffer.trim()) consumeEvent(buffer);
  } catch (error) {
    if (error instanceof Error && error.name === "AbortError") throw error;
    return { ok: false, status: 502, detail: "stream_read_failed", text: fullText };
  } finally {
    reader.releaseLock();
  }
  if (providerStreamError) {
    return { ok: false, status: 502, detail: "provider_stream_error:" + providerStreamError, text: fullText };
  }
  if (!fullText.trim()) return { ok: false, status: 502, detail: "empty_model_response", text: "" };
  return { ok: true, status: 200, text: fullText.trim() };
}

async function generateWithFallback(opts: {
  apiKey: string;
  systemInstruction: string;
  history: ClientHistoryItem[];
  message: string;
  attachments: GeminiPart[];
  maxOutputTokens: number;
  models: string[];
  signal: AbortSignal;
  onText: (delta: string) => void;
}): Promise<{ ok: true; text: string; model: string } | { ok: false; status: number; detail: string; text: string }> {
  for (let modelIndex = 0; modelIndex < opts.models.length; modelIndex++) {
    const model = opts.models[modelIndex];
    const attempt = modelIndex + 1;
    if (opts.signal.aborted) return { ok: false, status: 499, detail: "client_cancelled", text: "" };

    const attemptController = new AbortController();
    const relayAbort = () => attemptController.abort();
    opts.signal.addEventListener("abort", relayAbort, { once: true });
    let timedOut = false;
    const startedAt = Date.now();
    const timeout = setTimeout(() => {
      timedOut = true;
      attemptController.abort();
    }, 60_000);

    try {
      const response = await requestGeminiStream({
        apiKey: opts.apiKey, model, systemInstruction: opts.systemInstruction,
        history: opts.history, message: opts.message, attachments: opts.attachments,
        maxOutputTokens: opts.maxOutputTokens, signal: attemptController.signal,
      });
      const result = await readGeminiSse(response, opts.onText);
      const elapsedMs = Date.now() - startedAt;

      if (result.ok) {
        console.info("SAHABAT_AI_UPSTREAM_SUCCESS", JSON.stringify({
          model, attempt, elapsed_ms: elapsedMs, provider_http_status: response.status,
        }));
        return { ok: true, text: result.text, model };
      }

      const resultDetail = result.detail ?? "";
      const failureKind = response.status === 401 ? "provider_authentication_failed"
        : response.status === 403 ? "provider_access_denied"
        : response.status === 404 ? "provider_model_or_endpoint_not_found"
        : response.status === 429 ? "provider_rate_or_quota_limited"
        : response.status >= 500 ? "provider_server_error"
        : resultDetail.startsWith("provider_stream_error:") ? "provider_stream_error"
        : resultDetail === "empty_model_response" ? "empty_model_response"
        : "provider_http_error";

      console.error("SAHABAT_AI_UPSTREAM_FAILURE", JSON.stringify({
        model, attempt, elapsed_ms: elapsedMs, provider_http_status: response.status,
        failure_kind: failureKind, provider_stream_error: resultDetail.startsWith("provider_stream_error:")
          ? resultDetail.slice(22, 140) : undefined,
        fallback_available: modelIndex < opts.models.length - 1,
      }));

      if (result.text || !(result.status === 429 || result.status >= 500 || result.status === 404)) {
        return { ok: false, status: result.status, detail: result.detail || "upstream_error", text: result.text };
      }
      if (modelIndex === opts.models.length - 1) {
        return { ok: false, status: result.status, detail: result.detail || "upstream_error", text: "" };
      }
    } catch (error) {
      const elapsedMs = Date.now() - startedAt;
      if (opts.signal.aborted) {
        return { ok: false, status: 499, detail: "client_cancelled", text: "" };
      }

      const errorName = error instanceof Error ? error.name : "unknown";
      const failureKind = timedOut ? "upstream_timeout" : "network_or_fetch_error";
      console.error("SAHABAT_AI_UPSTREAM_FAILURE", JSON.stringify({
        model, attempt, elapsed_ms: elapsedMs, failure_kind: failureKind,
        timeout_ms: 60_000, error_name: errorName,
        fallback_available: modelIndex < opts.models.length - 1,
      }));

      if (modelIndex === opts.models.length - 1) {
        return {
          ok: false, status: 502,
          detail: timedOut ? "upstream_timeout" : "upstream_fetch_failed",
          text: "",
        };
      }
    } finally {
      clearTimeout(timeout);
      opts.signal.removeEventListener("abort", relayAbort);
    }
  }
  return { ok: false, status: 502, detail: "upstream_error", text: "" };
}
Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  const uid = firebaseUidFromVerifiedRequest(request);
  if (!uid) {
    return Response.json({ error: "unauthorized" }, { status: 401, headers: CORS_HEADERS });
  }

  let supabase: ReturnType<typeof createAdminClient>;
  try {
    supabase = createAdminClient();
  } catch {
    return Response.json({ error: "service_unavailable" }, { status: 503, headers: CORS_HEADERS });
  }

  const { data: configRow, error: configError } = await supabase
    .from("ai_chat_config")
    .select("enabled, daily_limit, max_context_messages, max_output_tokens, free_max_output_tokens, paid_max_output_tokens, default_tone, maintenance_message, tiers")
    .eq("id", true)
    .maybeSingle();

  if (configError) {
    console.error("Sahabat config lookup failed", configError.code);
    return Response.json({
      error: "config_load_failed",
      message: "Pengaturan Sahabat DesaPay belum dapat dibaca. Silakan coba lagi sebentar.",
    }, { status: 503, headers: CORS_HEADERS });
  }
  if (!configRow) {
    return Response.json({
      error: "config_missing",
      message: "Pengaturan Sahabat DesaPay belum tersedia. Hubungi admin.",
    }, { status: 503, headers: CORS_HEADERS });
  }

  const freeTierModels = configuredFreeTierModels(configRow.tiers);
  if (freeTierModels.length === 0) {
    return Response.json({ error: "ai_model_not_configured", message: "Admin belum mengatur model untuk tier Gratis." }, { status: 503, headers: CORS_HEADERS });
  }
  const freeTier = Array.isArray(configRow?.tiers)
    ? (configRow!.tiers as Array<Record<string, unknown>>).find((tier) => String(tier.id ?? "").toLowerCase() === "gratis" && tier.paid !== true)
    : undefined;
  const config = {
    enabled: configRow?.enabled ?? true,
    dailyLimit: Number(configRow?.daily_limit ?? 20),
    maxContextMessages: Math.min(Number(configRow?.max_context_messages ?? 6), MAX_HISTORY_HARD_CAP),
    maxOutputTokens: Math.min(Math.max(Number(freeTier?.max_output_tokens ?? configRow?.free_max_output_tokens ?? configRow?.max_output_tokens ?? DEFAULT_OUTPUT_TOKENS), 64), MAX_OUTPUT_TOKENS_CAP),
    defaultTone: String(configRow?.default_tone ?? "santai"),
    maintenanceMessage: String(
      configRow?.maintenance_message ??
        "Sahabat DesaPay sedang istirahat sebentar untuk perawatan. Silakan coba lagi nanti ya.",
    ),
  };

  // GET returns live quota & feature config for the header badge without spending tokens.
  if (request.method === "GET") {
    const todayWib = new Date(Date.now() + 7 * 3600 * 1000).toISOString().slice(0, 10);
    const { data: quotaRow } = await supabase
      .from("ai_chat_quotas")
      .select("used_count, quota_date")
      .eq("user_id", uid)
      .eq("quota_date", todayWib)
      .maybeSingle();

    const used = Number(quotaRow?.used_count ?? 0);
    return Response.json({
      enabled: config.enabled,
      maintenanceMessage: config.maintenanceMessage,
      dailyLimit: config.dailyLimit,
      usedCount: used,
      remaining: Math.max(config.dailyLimit - used, 0),
      maxContextMessages: config.maxContextMessages,
      defaultTone: config.defaultTone,
    }, { headers: CORS_HEADERS });
  }

  if (request.method !== "POST") {
    return Response.json({ error: "method_not_allowed" }, { status: 405, headers: CORS_HEADERS });
  }

  if (!config.enabled) {
    return Response.json({
      error: "feature_disabled",
      message: config.maintenanceMessage,
    }, { status: 503, headers: CORS_HEADERS });
  }

  const geminiApiKey = Deno.env.get("GEMINI_API_KEY") || "";
  if (!geminiApiKey) {
    return Response.json({
      error: "gemini_not_configured",
      message: "Layanan Sahabat DesaPay belum dikonfigurasi oleh admin.",
    }, { status: 503, headers: CORS_HEADERS });
  }

  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "invalid_json" }, { status: 400, headers: CORS_HEADERS });
  }

  const message = typeof body.message === "string"
    ? body.message.trim().slice(0, MAX_SINGLE_MESSAGE_CHARS)
    : "";
  if (!message) {
    return Response.json({ error: "empty_message" }, { status: 400, headers: CORS_HEADERS });
  }

  const attachmentParts = parseAttachmentParts(body.attachments);
  if (!attachmentParts) {
    return Response.json({ error: "invalid_attachment" }, { status: 400, headers: CORS_HEADERS });
  }
  const requestedContext = typeof body.contextLimit === "number"
    ? Math.floor(body.contextLimit)
    : config.maxContextMessages;
  const effectiveContext = Math.min(Math.max(requestedContext, 2), config.maxContextMessages);
  const history = sanitizeHistory(body.history, effectiveContext);

  const requestedTone = typeof body.tone === "string" && body.tone in TONE_ADDONS
    ? body.tone
    : config.defaultTone;
  const systemInstruction = `${BASE_SYSTEM_INSTRUCTION} ${TONE_ADDONS[requestedTone] || TONE_ADDONS.santai}`;

  const inTokenEstimate =
    estimateTokens(systemInstruction) +
    history.reduce((sum, item) => sum + estimateTokens(item.content), 0) +
    estimateTokens(message) +
    attachmentParts.reduce((sum, part) => sum + estimateTokens("text" in part ? part.text : part.inline_data.data), 0);

  // Atomic daily quota check & increment before hitting Gemini.
  const { data: quotaResult, error: quotaError } = await supabase.rpc("consume_ai_chat_quota", {
    p_user_id: uid,
    p_daily_limit: config.dailyLimit,
    p_input_tokens_est: inTokenEstimate,
  });

  if (quotaError || !quotaResult || typeof quotaResult !== "object" || Array.isArray(quotaResult)) {
    console.error("Sahabat quota RPC failed", quotaError?.code ?? "invalid_rpc_result");
    return Response.json({
      error: "quota_check_failed",
      message: "Pemeriksaan kuota Sahabat sedang bermasalah. Silakan coba lagi sebentar.",
    }, { status: 500, headers: CORS_HEADERS });
  }

  const quota = quotaResult as { allowed?: boolean; used_count?: number; remaining?: number; quota_date?: string };
  if (typeof quota.allowed !== "boolean" || typeof quota.used_count !== "number" ||
      typeof quota.remaining !== "number" || typeof quota.quota_date !== "string") {
    console.error("Sahabat quota RPC returned an invalid payload");
    return Response.json({
      error: "quota_result_invalid",
      message: "Data kuota Sahabat belum valid. Silakan coba lagi sebentar.",
    }, { status: 500, headers: CORS_HEADERS });
  }

  if (!quota.allowed) {
    return Response.json({
      error: "quota_exhausted",
      message: QUOTA_EXHAUSTED_MESSAGE,
      dailyLimit: config.dailyLimit,
      usedCount: quota.used_count,
      remaining: 0,
    }, { status: 429, headers: CORS_HEADERS });
  }

  const quotaDate = quota.quota_date;
  if (!quotaDate) {
    return Response.json({ error: "quota_date_missing" }, { status: 500, headers: CORS_HEADERS });
  }
  const refundQuota = async () => {
    const { error: refundError } = await supabase.rpc("refund_ai_chat_quota", {
      p_user_id: uid, p_quota_date: quotaDate,
    });
    if (refundError) console.error("AI quota refund failed", refundError.code);
  };
  const wantsStream = body.stream === true;
  const abortController = new AbortController();
  let clientCancelled = false;
  const generate = (onText: (delta: string) => void) => generateWithFallback({
    apiKey: geminiApiKey, systemInstruction, history, message,
    attachments: attachmentParts, maxOutputTokens: config.maxOutputTokens, models: freeTierModels,
    signal: abortController.signal, onText,
  });
  const failurePayload = {
    error: "upstream_ai_error",
    message: "Maaf, Sahabat DesaPay lagi sibuk sebentar. Coba kirim ulang ya!",
    dailyLimit: config.dailyLimit, usedCount: quota.used_count, remaining: quota.remaining,
  };
  if (!wantsStream) {
    const result = await generate(() => {});
    if (!result.ok) {
      if (result.status !== 499) await refundQuota();
      return Response.json({ ...failurePayload, status: result.status }, { status: 502, headers: CORS_HEADERS });
    }
    const replyText = result.text
      .replace(/(Catatan penting:\s*sebelum kirim kode[^\n]*\n?)\s*\1+/gi, "$1")
      .trim();
    return Response.json({
      reply: replyText, model: result.model, model_used: result.model,
      dailyLimit: config.dailyLimit,
      usedCount: quota.used_count, remaining: quota.remaining,
      action: detectActionSuggestion(message + " " + replyText) ?? null,
      contextUsed: history.length,
    }, { headers: CORS_HEADERS });
  }

  const encoder = new TextEncoder();
  const encodeEvent = (event: string, payload: unknown) =>
    encoder.encode("event: " + event + "\ndata: " + JSON.stringify(payload) + "\n\n");
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      void (async () => {
        const result = await generate((delta) => {
          if (clientCancelled) return;
          try { controller.enqueue(encodeEvent("delta", { text: delta })); } catch { /* client disconnected */ }
        });
        if (clientCancelled) return;
        if (!result.ok) {
          if (result.status !== 499) await refundQuota();
          try { controller.enqueue(encodeEvent("error", failurePayload)); controller.close(); } catch { /* already closed */ }
          return;
        }
        try {
          controller.enqueue(encodeEvent("done", {
            model: result.model, dailyLimit: config.dailyLimit, usedCount: quota.used_count,
            remaining: quota.remaining, action: detectActionSuggestion(message + " " + result.text) ?? null,
            contextUsed: history.length,
          }));
          controller.close();
        } catch { /* client disconnected */ }
      })().catch(async (error) => {
        if (!clientCancelled) {
          await refundQuota();
          try { controller.enqueue(encodeEvent("error", failurePayload)); controller.close(); } catch { /* already closed */ }
        }
        console.error("Sahabat DesaPay stream failed", error instanceof Error ? error.message : "unknown");
      });
    },
    cancel() {
      clientCancelled = true;
      abortController.abort();
    },
  });
  return new Response(stream, {
    headers: { ...CORS_HEADERS, "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-cache, no-transform", Connection: "keep-alive",
      "X-Accel-Buffering": "no" },
  });
});
