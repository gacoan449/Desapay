import { createAdminClient } from "../_shared/admin_client.ts";
import { firebaseUidFromVerifiedRequest } from "../_shared/firebase_uid.ts";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};

const PRIMARY_MODEL = "gemini-2.5-flash-lite";
const FALLBACK_MODEL = "gemini-2.5-flash";
const MAX_SINGLE_MESSAGE_CHARS = 600;
const MAX_HISTORY_HARD_CAP = 12;

const TONE_ADDONS: Record<string, string> = {
  santai: "Gaya bahasa: santai, hangat, akrab, seperti teman dekat yang sopan.",
  seimbang: "Gaya bahasa: ramah, jelas, rapi, dan tetap terasa manusiawi.",
  solutif: "Gaya bahasa: ringkas, fokus solusi praktis dalam poin pendek bila perlu.",
};

const BASE_SYSTEM_INSTRUCTION =
  "Kamu adalah 'Sahabat DesaPay', teman ngobrol, curhat, dan asisten harian yang ramah, hangat, empatik, dan asik di aplikasi DesaPay. " +
  "Gunakan bahasa Indonesia santai yang sopan. Jawab ringkas, padat, dan nyaman dibaca di layar HP (maksimal 2-3 kalimat per balasan). " +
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
    const content = typeof rec.content === "string"
      ? rec.content.trim().slice(0, MAX_SINGLE_MESSAGE_CHARS)
      : "";
    if (!content) continue;
    cleaned.push({ role, content });
  }
  return cleaned.slice(-cap);
}

async function callGeminiModel(opts: {
  apiKey: string;
  model: string;
  systemInstruction: string;
  history: ClientHistoryItem[];
  message: string;
  maxOutputTokens: number;
}): Promise<{ ok: true; text: string } | { ok: false; status: number; detail: string }> {
  const contents = [
    ...opts.history.map((m) => ({
      role: m.role === "assistant" ? "model" : "user",
      parts: [{ text: m.content }],
    })),
    { role: "user", parts: [{ text: opts.message }] },
  ];

  const endpoint =
    `https://generativelanguage.googleapis.com/v1beta/models/${opts.model}:generateContent`;

  const response = await fetch(endpoint, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": opts.apiKey,
    },
    body: JSON.stringify({
      system_instruction: { parts: [{ text: opts.systemInstruction }] },
      contents,
      generationConfig: {
        maxOutputTokens: opts.maxOutputTokens,
        temperature: 0.8,
        topP: 0.9,
      },
    }),
  });

  if (!response.ok) {
    const detail = await response.text().catch(() => "");
    return { ok: false, status: response.status, detail: detail.slice(0, 240) };
  }

  const data = await response.json() as {
    candidates?: Array<{
      content?: { parts?: Array<{ text?: string }> };
    }>;
  };
  const reply = data.candidates?.[0]?.content?.parts
    ?.map((p) => p.text || "")
    .join("")
    .trim();

  if (!reply) {
    return { ok: false, status: 502, detail: "empty_model_response" };
  }
  return { ok: true, text: reply };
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

  const { data: configRow } = await supabase
    .from("ai_chat_config")
    .select("enabled, daily_limit, max_context_messages, max_output_tokens, default_tone, maintenance_message")
    .eq("id", "global")
    .maybeSingle();

  const config = {
    enabled: configRow?.enabled ?? true,
    dailyLimit: Number(configRow?.daily_limit ?? 20),
    maxContextMessages: Math.min(Number(configRow?.max_context_messages ?? 6), MAX_HISTORY_HARD_CAP),
    maxOutputTokens: Math.min(Math.max(Number(configRow?.max_output_tokens ?? 180), 64), 400),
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

  const requestedContext = typeof body.maxContext === "number"
    ? Math.floor(body.maxContext)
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
    estimateTokens(message);

  // Atomic daily quota check & increment before hitting Gemini.
  const { data: quotaResult, error: quotaError } = await supabase.rpc("consume_ai_chat_quota", {
    p_user_id: uid,
    p_daily_limit: config.dailyLimit,
    p_in_tokens: inTokenEstimate,
    p_out_tokens: 0,
  });

  if (quotaError || !Array.isArray(quotaResult) || quotaResult.length === 0) {
    return Response.json({ error: "quota_check_failed" }, { status: 500, headers: CORS_HEADERS });
  }

  const quota = quotaResult[0] as { allowed: boolean; used_count: number; remaining: number };
  if (!quota.allowed) {
    return Response.json({
      error: "quota_exhausted",
      message: QUOTA_EXHAUSTED_MESSAGE,
      dailyLimit: config.dailyLimit,
      usedCount: quota.used_count,
      remaining: 0,
    }, { status: 429, headers: CORS_HEADERS });
  }

  let result = await callGeminiModel({
    apiKey: geminiApiKey,
    model: PRIMARY_MODEL,
    systemInstruction,
    history,
    message,
    maxOutputTokens: config.maxOutputTokens,
  });

  let usedModel = PRIMARY_MODEL;
  if (!result.ok && (result.status === 429 || result.status >= 500 || result.status === 404)) {
    usedModel = FALLBACK_MODEL;
    result = await callGeminiModel({
      apiKey: geminiApiKey,
      model: FALLBACK_MODEL,
      systemInstruction,
      history,
      message,
      maxOutputTokens: config.maxOutputTokens,
    });
  }

  if (!result.ok) {
    return Response.json({
      error: "upstream_ai_error",
      message: "Maaf, Sahabat DesaPay lagi sibuk sebentar. Coba kirim ulang ya!",
      status: result.status,
      dailyLimit: config.dailyLimit,
      usedCount: quota.used_count,
      remaining: quota.remaining,
    }, { status: 502, headers: CORS_HEADERS });
  }

  return Response.json({
    reply: result.text,
    model: usedModel,
    dailyLimit: config.dailyLimit,
    usedCount: quota.used_count,
    remaining: quota.remaining,
    action: detectActionSuggestion(`${message} ${result.text}`) ?? null,
    contextUsed: history.length,
  }, { headers: CORS_HEADERS });
});
