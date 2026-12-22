import { createClient } from "npm:@supabase/supabase-js@2";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";

const PROJECT_ID = "desapay-9918f";
const PRIMARY_MODEL = "gemini-2.5-flash-lite";
const FALLBACK_MODEL = "gemini-2.5-flash";
const EXHAUSTED = "Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!";
const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
  "access-control-allow-methods": "GET, POST, OPTIONS",
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
};
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: cors });
type Config = {
  enabled: boolean; daily_limit: number; max_context_messages: number;
  max_output_tokens: number; default_tone: string; maintenance_message: string;
};
const DEFAULT_CONFIG: Config = {
  enabled: true, daily_limit: 20, max_context_messages: 6,
  max_output_tokens: 180, default_tone: "santai",
  maintenance_message: "Sahabat DesaPay sedang istirahat sebentar. Coba lagi nanti ya.",
};
function getAction(text: string) {
  const rules: Array<[RegExp, {label:string;target:string}]> = [
    [/(saldo|dompet|wallet|top\s?up|isi saldo)/i,{label:"Buka Dompet",target:"wallet"}],
    [/(pulsa|paket data|token pln|listrik|ppob|tagihan|voucher game)/i,{label:"Buka PPOB",target:"ppob"}],
    [/(belanja|pesanan|kurir|toko|produk)/i,{label:"Buka Belanjaku",target:"belanjaku"}],
    [/(cs|customer service|komplain|keluhan|bantuan admin|hubungi)/i,{label:"Hubungi CS",target:"cs"}],
  ];
  return rules.find(([pattern])=>pattern.test(text))?.[1] ?? null;
}
function toneInstruction(tone: string) {
  if (tone === "solutif") return "Utamakan langkah praktis dan solusi yang jelas.";
  if (tone === "seimbang") return "Seimbangkan kehangatan, empati, dan informasi yang rapi.";
  return "Gunakan gaya santai, hangat, akrab, dan sopan.";
}
async function gemini(apiKey: string, model: string, contents: unknown[], config: Config, tone: string) {
  const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${encodeURIComponent(apiKey)}`, {
    method:"POST", headers:{"content-type":"application/json"},
    body:JSON.stringify({
      systemInstruction:{parts:[{text:`Kamu Sahabat DesaPay, teman ngobrol, curhat, dan asisten harian pengguna DesaPay. ${toneInstruction(tone)} Balas dalam bahasa Indonesia santai dan sopan, empatik, maksimal 2-3 kalimat. Jangan pernah meminta PIN, OTP, password, kode verifikasi, atau data rahasia. Jangan mengarang status transaksi/saldo. Bila relevan arahkan secara ramah ke fitur Top Up/Dompet, PPOB, Belanjaku, atau Customer Service DesaPay.`}]},
      contents, generationConfig:{temperature:0.8,maxOutputTokens:config.max_output_tokens},
    }),
  });
  return response;
}
Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok",{headers:cors});
  if (!["GET","POST"].includes(request.method)) return json({error:"method_not_allowed"},405);
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ?? json({error:"unauthorized"},401);
  const uid = String(auth.claims.sub ?? "");
  if (auth.claims.email_verified !== true) return json({error:"email_not_verified"},403);
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!url || !serviceKey) return json({error:"backend_unavailable"},503);
  const db = createClient(url,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:configRow,error:configError} = await db.from("ai_chat_config").select("*").eq("singleton",true).maybeSingle();
  if (configError) return json({error:"config_unavailable"},503);
  const config = {...DEFAULT_CONFIG,...(configRow ?? {})} as Config;
  const quotaDate = new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Jakarta",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
  const {data:quota} = await db.from("ai_chat_quotas").select("used_count").eq("user_id",uid).eq("quota_date",quotaDate).maybeSingle();
  const used = Number(quota?.used_count ?? 0);
  const status = {enabled:config.enabled,remaining:Math.max(0,config.daily_limit-used),dailyLimit:config.daily_limit,used,contextMessages:config.max_context_messages,maxOutputTokens:config.max_output_tokens,defaultTone:config.default_tone};
  if (request.method === "GET") return json({...status,maintenanceMessage:config.maintenance_message});
  let body: Record<string,unknown>;
  try { const parsed=await request.json(); if (!parsed || typeof parsed!=="object" || Array.isArray(parsed)) throw new Error(); body=parsed; }
  catch { return json({error:"invalid_json"},400); }

  if (body.adminAction === "update_config") {
    const firebase = auth.claims.firebase && typeof auth.claims.firebase==="object" ? auth.claims.firebase as Record<string,unknown> : {};
    if (auth.claims.adminRole!=="super_admin" || firebase.sign_in_second_factor!=="totp") return json({error:"forbidden"},403);
    const next = body.config && typeof body.config==="object" ? body.config as Record<string,unknown> : {};
    const update = {
      enabled: next.enabled === true,
      daily_limit: Math.max(0,Math.min(500,Number(next.daily_limit ?? 20)|0)),
      max_context_messages: Math.max(1,Math.min(12,Number(next.max_context_messages ?? 6)|0)),
      max_output_tokens: Math.max(32,Math.min(2048,Number(next.max_output_tokens ?? 180)|0)),
      default_tone: ["santai","seimbang","solutif"].includes(String(next.default_tone)) ? String(next.default_tone) : "santai",
      maintenance_message: String(next.maintenance_message ?? DEFAULT_CONFIG.maintenance_message).trim().slice(0,240),
      updated_at: new Date().toISOString(),
    };
    const {error} = await db.from("ai_chat_config").update(update).eq("singleton",true);
    if (error) return json({error:"config_update_failed"},500);
    return json({saved:true,config:update});
  }

  if (!config.enabled) return json({error:"maintenance",message:config.maintenance_message,...status},503);
  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!apiKey) return json({error:"ai_not_configured",message:"Layanan AI belum dikonfigurasi."},503);
  const message = typeof body.message==="string" ? body.message.trim().slice(0,600) : "";
  if (!message) return json({error:"message_required"},400);
  const requested = Math.max(1,Math.min(12,Number(body.contextLimit ?? config.max_context_messages)|0));
  const contextLimit = Math.min(requested,config.max_context_messages,12);
  const rawHistory = Array.isArray(body.history) ? body.history.slice(-contextLimit) : [];
  const contents = rawHistory.filter((item): item is Record<string,unknown> => !!item && typeof item==="object")
    .filter(item => ["user","model"].includes(String(item.role)) && typeof item.text==="string")
    .map(item=>({role:item.role,parts:[{text:String(item.text).slice(0,600)}]}));
  contents.push({role:"user",parts:[{text:message}]});
  const consumed = await db.rpc("consume_ai_chat_quota",{p_user_id:uid,p_input_tokens_est:Math.ceil((message.length+JSON.stringify(contents).length)/4)});
  if (consumed.error) return json({error:"quota_unavailable"},503);
  const quota = Array.isArray(consumed.data) ? consumed.data[0] : consumed.data;
  if (!quota?.allowed) return json({error:"quota_exhausted",message:EXHAUSTED,remaining:0,dailyLimit:quota?.daily_limit ?? config.daily_limit},429);

  let response = await gemini(apiKey,PRIMARY_MODEL,contents,config,String(body.tone ?? config.default_tone));
  if ([404,429,500,502,503,504].includes(response.status)) {
    response = await gemini(apiKey,FALLBACK_MODEL,contents,config,String(body.tone ?? config.default_tone));
  }
  if (!response.ok) return json({error:"ai_provider_error",message:"Sahabat DesaPay belum bisa membalas. Coba lagi sebentar ya."},502);
  const result = await response.json();
  const reply = String(result?.candidates?.[0]?.content?.parts?.map((p: {text?:string})=>p.text??"").join("") ?? "").trim();
  if (!reply) return json({error:"empty_ai_response"},502);
  const outputEstimate = Math.ceil(reply.length/4);
  await db.rpc("record_ai_chat_output_usage",{p_user_id:uid,p_output_tokens_est:outputEstimate});
  const action = getAction(message);
  return json({reply,action,remaining:quota.remaining,dailyLimit:quota.daily_limit,used:quota.used_count,contextMessages:contextLimit});
});
