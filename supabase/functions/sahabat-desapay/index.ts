import { createClient } from "npm:@supabase/supabase-js@2.49.1";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") || "";
const MODEL_CHAIN = [
  "gemma-4-26b-a4b-it",
  "gemini-3.1-flash-lite",
  "gemini-3.5-flash-lite",
] as const;
const MAX_CONTEXT_MESSAGES = 4;
const MAX_OUTPUT_TOKENS = 160;
const DAILY_LIMIT_DEFAULT = 20;
type Json = Record<string, unknown>;
const db = SUPABASE_URL && SERVICE_KEY
  ? createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false, autoRefreshToken: false } })
  : null;

function response(request: Request, data: unknown, status = 200): Response {
  const origin = request.headers.get("origin");
  const allowed = (Deno.env.get("ADMIN_ALLOWED_ORIGINS") || "https://desapay.web.app,https://desapay.firebaseapp.com,https://desapay-9918f.web.app,https://desapay-9918f.firebaseapp.com,https://gacoan449.github.io")
    .split(",").map((v) => v.trim()).filter(Boolean);
  const corsOrigin = origin ? (allowed.includes(origin) ? origin : "null") : "*";
  return Response.json(data, { status, headers: {
    "content-type": "application/json", "cache-control": "no-store",
    "access-control-allow-origin": corsOrigin,
    "access-control-allow-headers": "authorization, apikey, x-client-info, content-type",
    "access-control-allow-methods": "GET, POST, OPTIONS",
    "vary": "Origin",
  }});
}
function text(v: unknown, max: number): string { return typeof v === "string" ? v.trim().slice(0,max) : ""; }
function int(v: unknown, fallback: number, min: number, max: number): number {
  const n = typeof v === "number" ? Math.floor(v) : Number(v);
  return Number.isFinite(n) ? Math.max(min, Math.min(max,n)) : fallback;
}
async function config(): Promise<Json> {
  if (!db) throw new Error("backend_not_configured");
  const { data, error } = await db.from("ai_chat_config").select("*").eq("id", true).single();
  if (error || !data) throw new Error("ai_chat_config_unavailable");
  return data as Json;
}
function adminAllowed(claims: Json): boolean {
  if (claims.adminRole !== "super_admin") return false;
  const firebase = claims.firebase && typeof claims.firebase === "object"
    ? claims.firebase as Json
    : {};
  return firebase.sign_in_second_factor === "totp";
}
async function adminConfigUpdate(value: Json): Promise<Json> {
  if (!db) throw new Error("backend_not_configured");
  const update = {
    enabled: value.enabled === true,
    daily_limit: int(value.daily_limit, DAILY_LIMIT_DEFAULT, 0, 500),
    max_context_messages: MAX_CONTEXT_MESSAGES,
    max_output_tokens: MAX_OUTPUT_TOKENS,
    default_tone: ["santai","seimbang","solutif"].includes(text(value.default_tone,20)) ? text(value.default_tone,20) : "santai",
    maintenance_message: text(value.maintenance_message, 240) || "Sahabat DesaPay sedang istirahat sebentar. Coba lagi nanti ya.",
    updated_at: new Date().toISOString(),
  };
  const { data, error } = await db.from("ai_chat_config").update(update).eq("id", true).select("*").single();
  if (error || !data) throw new Error("ai_chat_config_update_failed");
  return data as Json;
}
function detectAction(input: string): Json | null {
  const s = input.toLowerCase();
  if (/\b(saldo|dompet|top\s?up|isi saldo|transfer|tarik saldo)\b/.test(s)) return {label:"Buka Dompet",target:"wallet"};
  if (/\b(pulsa|paket data|pln|token listrik|ewallet|e-wallet|ppob|tagihan)\b/.test(s)) return {label:"Buka PPOB",target:"ppob"};
  if (/\b(belanja|belanjaku|kurir|pesanan|sembako)\b/.test(s)) return {label:"Buka Belanjaku",target:"belanjaku"};
  if (/\b(cs|customer service|keluhan|komplain|bantuan admin)\b/.test(s)) return {label:"Hubungi CS",target:"cs"};
  return null;
}
function estimateTokens(s: string): number { return Math.max(1, Math.ceil(s.length / 4)); }
async function gemini(model: string, prompt: string, history: Array<{role:string;parts:Array<{text:string}>}>, tone: string, maxOutputTokens: number, signal?: AbortSignal) {
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;
  const toneText = tone === "solutif" ? "solutif dan langsung memberi langkah praktis" : tone === "seimbang" ? "ramah, rapi, dan seimbang" : "santai, hangat, akrab, dan sopan";
  const contents = [...history, {role:"user",parts:[{text:prompt}]}];
  const systemText = `Kamu Sahabat DesaPay, teman ngobrol, curhat, dan asisten harian pengguna DesaPay. Gunakan bahasa Indonesia ${toneText}. Dengarkan dengan empati, jangan menghakimi. Jawab maksimal 2-3 kalimat ringkas. Bila relevan arahkan dengan ramah ke fitur Top Up, PPOB, Belanjaku, atau Customer Service. Jangan pernah meminta PIN, OTP, password, kode keamanan, atau rahasia akun. Jangan mengaku bisa melihat saldo atau melakukan transaksi. Untuk masalah darurat/berbahaya, sarankan menghubungi bantuan manusia yang tepat. Langsung berikan jawaban akhir dalam bahasa Indonesia yang ramah dan singkat. Jangan pernah menampilkan proses berpikir, analisis, poin constraint, peran, atau draf jawaban.`;
  const baseConfig = {temperature:0.8,maxOutputTokens};
  const send = (thinking: boolean) => fetch(url, {
    method:"POST", signal,
    headers:{"content-type":"application/json","x-goog-api-key":GEMINI_API_KEY},
    body:JSON.stringify({
      systemInstruction:{parts:[{text:systemText}]},
      contents,
      generationConfig: thinking ? {...baseConfig,thinkingConfig:{thinkingBudget:0}} : baseConfig
    })
  });
  const first = await send(true);
  // Some models (notably Gemma variants) may reject thinkingConfig.
  // Retry that same model once without the optional field before using the next model.
  return first.status === 400 ? await send(false) : first;
}
function visibleAnswer(payload: Json): string {
  const candidates = Array.isArray(payload.candidates) ? payload.candidates as Json[] : [];
  const content = candidates[0]?.content && typeof candidates[0].content === "object"
    ? candidates[0].content as Json : {};
  const parts = Array.isArray(content.parts) ? content.parts as Json[] : [];
  return parts
    .filter((part) => part && typeof part === "object" &&
      !(part as Json).thought && typeof (part as Json).text === "string")
    .map((part) => text((part as Json).text,2000))
    .join("").trim();
}
Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return response(request,{ok:true});
  if (!["GET","POST"].includes(request.method)) return response(request,{error:"method_not_allowed"},405);
  const bearer = request.headers.get("authorization")?.match(/^Bearer\s+(.+)$/i)?.[1] || "";
  const claims = await verifyFirebaseIdToken(bearer,{projectId:PROJECT_ID});
  if (!claims) return response(request,{error:"unauthorized"},401);
  const uid = text(claims.sub,128);
  if (!uid) return response(request,{error:"unauthorized"},401);
  try {
    const cfg = await config();
    if (request.method === "GET") {
      if (await adminAllowed(claims as Json)) return response(request,{config:cfg});
      const date = new Date(Date.now() + 7 * 60 * 60 * 1000).toISOString().slice(0,10);
      const { data } = await db!.from("ai_chat_quotas").select("used_count").eq("user_id",uid).eq("quota_date",date).maybeSingle();
      const limit = int(cfg.daily_limit,20,0,500), used = int(data?.used_count,0,0,100000);
      return response(request,{enabled:cfg.enabled===true,dailyLimit:limit,used,remaining:Math.max(0,limit-used),
        maxContextMessages:MAX_CONTEXT_MESSAGES,defaultTone:text(cfg.default_tone,20),
        maintenanceMessage:text(cfg.maintenance_message,240)});
    }
    let body: Json;
    try { body = await request.json() as Json; } catch { return response(request,{error:"invalid_json"},400); }
    if (body.action === "admin_config") {
      if (!await adminAllowed(claims as Json)) return response(request,{error:"forbidden"},403);
      return response(request,{config:await adminConfigUpdate(body.config && typeof body.config==="object" ? body.config as Json : {})});
    }
    if (cfg.enabled !== true) return response(request,{error:"maintenance",message:text(cfg.maintenance_message,240)},503);
    if (!GEMINI_API_KEY) return response(request,{error:"ai_not_configured",message:"Layanan AI belum dikonfigurasi oleh admin."},503);
    const prompt = text(body.message,600);
    if (!prompt) return response(request,{error:"message_required"},400);
    if (typeof body.message === "string" && body.message.length > 600) return response(request,{error:"message_too_long"},413);
    const maxContext = MAX_CONTEXT_MESSAGES;
    const historyRaw = Array.isArray(body.history) ? body.history.slice(-maxContext) : [];
    const history = historyRaw.flatMap((item) => {
      if (!item || typeof item !== "object") return [];
      const role = (item as Json).role === "model" ? "model" : "user";
      const content = text((item as Json).text,600);
      return content ? [{role,parts:[{text:content}]}] : [];
    });
    const inputEstimate = estimateTokens([...history.map(x=>x.parts[0].text),prompt].join("\n"));
    const limit = int(cfg.daily_limit,20,0,500);
    const {data:quota,error:quotaError} = await db!.rpc("consume_ai_chat_quota",{
      p_user_id:uid,p_daily_limit:limit,p_input_tokens_est:inputEstimate,
    });
    if (quotaError) throw new Error("quota_service_unavailable");
    if (!quota?.allowed) return response(request,{error:"quota_exhausted",message:"Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!",remaining:0,used:quota?.used_count??limit},429);
    const outputLimit = MAX_OUTPUT_TOKENS;
    const tone = text(body.tone,20)||text(cfg.default_tone,20);
    let payload: Json | null = null;
    let lastModelStatus = 0;
    for (const model of MODEL_CHAIN) {
      try {
        const result = await gemini(model,prompt,history,tone,outputLimit,request.signal);
        lastModelStatus = result.status;
        if (!result.ok) continue;
        const candidatePayload = await result.json() as Json;
        const candidateAnswer = visibleAnswer(candidatePayload);
        if (!candidateAnswer) continue;
        payload = candidatePayload;
        break;
      } catch (error) {
        if (request.signal.aborted) throw error;
        // Network/transport or response parsing failure: try the next model.
      }
    }
    if (!payload) return response(request,{error:"model_unavailable",message:"Sahabat sedang sulit tersambung. Coba lagi sebentar ya.",remaining:quota.remaining,modelStatus:lastModelStatus||undefined},503);
    const answer = visibleAnswer(payload);
    if (!answer) return response(request,{error:"empty_model_response",message:"Jawaban belum tersedia. Coba tanyakan lagi ya."},503);
    const usage = payload.usageMetadata && typeof payload.usageMetadata==="object" ? payload.usageMetadata as Json : {};
    const outputTokens = int(usage.candidatesTokenCount,estimateTokens(answer),0,1000000);
    await db!.rpc("record_ai_chat_output_usage",{p_user_id:uid,p_output_tokens_est:outputTokens});
    return response(request,{reply:answer,remaining:quota.remaining,used:quota.used_count,
      action:detectAction(prompt),usage:{inputTokens:int(usage.promptTokenCount,inputEstimate,0,1000000),outputTokens}});
  } catch (error) {
    const message = error instanceof Error ? error.message : "request_failed";
    const status = message.includes("not_configured") ? 503 : message.includes("unavailable") ? 503 : 400;
    return response(request,{error:message},status);
  }
});
