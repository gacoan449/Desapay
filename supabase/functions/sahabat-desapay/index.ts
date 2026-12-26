import { createClient } from "npm:@supabase/supabase-js@2.49.1";
async function verifyFirebaseIdToken(token:string):Promise<Record<string, unknown>|null>{
 const project="desapay-9918f";const parts=token.split(".");if(parts.length!==3||token.length>16384)return null;
 const decode=(s:string)=>{try{return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-s.length%4)%4)),x=>x.charCodeAt(0))))}catch{return null}};
 const h=decode(parts[0]),claims=decode(parts[1]);if(!h||!claims||h.alg!=="RS256"||!h.kid)return null;
 const now=Math.floor(Date.now()/1000);
 if(claims.iss!=="https://securetoken.google.com/"+project||claims.aud!==project||typeof claims.sub!=="string"||claims.sub.length<1||claims.sub.length>128||typeof claims.exp!=="number"||!Number.isFinite(claims.exp)||claims.exp<=now||typeof claims.iat!=="number"||!Number.isFinite(claims.iat)||claims.iat>now+60||claims.exp<=claims.iat||typeof claims.auth_time!=="number"||!Number.isFinite(claims.auth_time)||claims.auth_time>now+60||claims.auth_time>claims.iat+60||("nbf" in claims&&(typeof claims.nbf!=="number"||!Number.isFinite(claims.nbf)||claims.nbf>now+60)))return null;
 const response=await fetch("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com");
 if(!response.ok)return null;const jwks=await response.json();const jwk=(jwks.keys||[]).find((k:any)=>k.kid===h.kid&&k.kty==="RSA"&&(k.alg===undefined||k.alg==="RS256")&&(k.use===undefined||k.use==="sig"));if(!jwk)return null;
 const key=await crypto.subtle.importKey("jwk",jwk,{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["verify"]);
 const sig=Uint8Array.from(atob(parts[2].replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-parts[2].length%4)%4)),x=>x.charCodeAt(0));
 const valid=await crypto.subtle.verify("RSASSA-PKCS1-v1_5",key,sig,new TextEncoder().encode(parts[0]+"."+parts[1]));
 return valid ? claims as Record<string, unknown> : null;
}


const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") || "";
const TAVILY_API_KEY = Deno.env.get("TAVILY_API_KEY") || "";
const JINA_API_KEY = Deno.env.get("JINA_API_KEY") || "";
const MAX_CONTEXT_MESSAGES = 4;
const MAX_OUTPUT_TOKENS = 640;
const DAILY_LIMIT_DEFAULT = 20;
const MODEL_TIMEOUT_MS = 25000;
const PLUGIN_TURN_TIMEOUT_MS = 65000;
const GEMINI_REQUEST_TIMEOUT_MS = 10000;
const WEB_SEARCH_TIMEOUT_MS = 8000;
const KEEPALIVE_INTERVAL_MS = 8000;
const MAX_ATTACHMENTS = 3;
const MAX_ATTACHMENT_BASE64_LEN = 4_200_000; // ~3 MB binary
const ALLOWED_MIME_TYPES = new Set([
  "image/jpeg",
  "image/jpg",
  "image/png",
  "image/webp",
  "application/pdf",
  "text/plain",
  "text/csv",
  "text/markdown",
]);

type Json = Record<string, unknown>;
type GeminiPart =
  | { text: string }
  | { inlineData: { mimeType: string; data: string } };
type HistoryItem = { role: string; parts: GeminiPart[] };
type AttachmentItem = { name: string; mimeType: string; dataBase64: string };
type WebSource = { title: string; url: string; snippet: string };

const db = SUPABASE_URL && SERVICE_KEY
  ? createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  })
  : null;

function corsHeaders(request: Request): Record<string, string> {
  const origin = request.headers.get("origin");
  const allowed = (Deno.env.get("ADMIN_ALLOWED_ORIGINS") ||
    "https://desapay.web.app,https://desapay.firebaseapp.com,https://desapay-9918f.web.app,https://desapay-9918f.firebaseapp.com,https://gacoan449.github.io")
    .split(",").map((v) => v.trim()).filter(Boolean);
  const corsOrigin = origin
    ? (allowed.includes(origin) ? origin : "null")
    : "*";
  return {
    "access-control-allow-origin": corsOrigin,
    "access-control-allow-headers":
      "authorization, apikey, x-client-info, content-type, accept",
    "access-control-allow-methods": "GET, POST, OPTIONS",
    "vary": "Origin",
  };
}

function response(request: Request, data: unknown, status = 200): Response {
  return Response.json(data, {
    status,
    headers: {
      "content-type": "application/json",
      "cache-control": "no-store",
      ...corsHeaders(request),
    },
  });
}

function sseResponse(
  request: Request,
  stream: ReadableStream<Uint8Array>,
): Response {
  return new Response(stream, {
    status: 200,
    headers: {
      "content-type": "text/event-stream; charset=utf-8",
      "cache-control": "no-cache, no-transform",
      "connection": "keep-alive",
      "x-accel-buffering": "no",
      ...corsHeaders(request),
    },
  });
}

function text(v: unknown, max: number): string {
  return typeof v === "string" ? v.trim().slice(0, max) : "";
}

function int(v: unknown, fallback: number, min: number, max: number): number {
  const n = typeof v === "number" ? Math.floor(v) : Number(v);
  return Number.isFinite(n) ? Math.max(min, Math.min(max, n)) : fallback;
}

function configuredModelChain(cfg: Json): string[] {
  const tiers = Array.isArray(cfg.tiers) ? (cfg.tiers as Json[]).filter((tier) => tier && typeof tier === "object" && (tier as Json).paid !== true) : [];
  const models: string[] = [];
  for (const tier of tiers) {
    if (!tier || typeof tier !== "object") continue;
    const list = Array.isArray(tier.models) ? tier.models as Json[] : [];
    for (const item of list) {
      if (!item || typeof item !== "object") continue;
      const id = text((item as Json).id, 160);
      if (id && !models.includes(id)) models.push(id);
    }
  }
  return models;
}

async function config(): Promise<Json> {
  if (!db) throw new Error("backend_not_configured");
  const { data, error } = await db.from("ai_chat_config").select("*").eq(
    "id",
    true,
  ).single();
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
  const update: Json = {
    enabled: value.enabled === true,
    daily_limit: int(value.daily_limit, DAILY_LIMIT_DEFAULT, 0, 500),
    max_context_messages: int(value.max_context_messages, MAX_CONTEXT_MESSAGES, 1, 12),
    max_output_tokens: int(value.max_output_tokens, MAX_OUTPUT_TOKENS, 32, 1000000),
    free_max_output_tokens: int(value.free_max_output_tokens ?? value.max_output_tokens, 640, 64, 1000000),
    paid_max_output_tokens: int(value.paid_max_output_tokens, 4096, 256, 1000000),
    default_daily_spend_limit_rp: int(value.default_daily_spend_limit_rp, 5000, 0, 1000000),
    default_tone:
      ["santai", "seimbang", "solutif"].includes(text(value.default_tone, 20))
        ? text(value.default_tone, 20)
        : "santai",
    maintenance_message: text(value.maintenance_message, 240) ||
      "Sahabat DesaPay sedang istirahat sebentar. Coba lagi nanti ya.",
    updated_at: new Date().toISOString(),
  };
  if (Array.isArray(value.tiers)) {
    const tiers: Json[] = value.tiers.slice(0, 20).map((raw): Json => {
      if (!raw || typeof raw !== "object") return {};
      const tier = raw as Json;
      const models = Array.isArray(tier.models) ? tier.models.slice(0, 12)
        .map((entry) => {
          if (!entry || typeof entry !== "object") return null;
          const model = entry as Json;
          const id = text(model.id, 160);
          if (!/^[a-zA-Z0-9][a-zA-Z0-9._:-]*$/.test(id)) return null;
          return { id, label: text(model.label, 100) || id };
        }).filter((entry) => entry !== null) : [];
      return { ...tier, max_output_tokens: int(tier.max_output_tokens, tier.paid === true ? 4096 : 1024, 64, 1000000), models };
    });
    if (!tiers.some((tier) => Array.isArray(tier.models) && tier.models.length > 0)) {
      throw new Error("at_least_one_model_required");
    }
    update.tiers = tiers;
  }
  const { data, error } = await db.from("ai_chat_config").update(update).eq(
    "id",
    true,
  ).select("*").single();
  if (error || !data) throw new Error("ai_chat_config_update_failed");
  return data as Json;
}

function asksForGithubAction(input: string): boolean {
  const s = input.toLowerCase().replace(/\s+/g, " ").trim();
  if (/\b(bukan|jangan|tidak|nggak|enggak|tanpa|never|not)\b.{0,55}\b(github|git hub|repo|repository)\b/.test(s)) return false;
  if (/\b(github|git hub|repo|repository|repositories)\b.{0,45}\b(bukan|jangan|tidak|nggak|enggak|tanpa|not)\b/.test(s)) return false;
  return /\b(daftar|tampilkan|lihat|buka|cek|periksa|cari|baca|ambil|unduh|download|buat|ubah|edit|perbarui|hapus|commit|push|merge|buatkan|perbaiki|deploy|jalankan)\b.{0,90}\b(github|git hub|repo|repository|repositories|branch|pull request|workflow|file)\b/.test(s)
    || /\b(github|git hub|repo|repository|repositories)\b.{0,90}\b(daftar|tampilkan|lihat|buka|cek|periksa|cari|baca|ambil|unduh|download|buat|ubah|edit|perbarui|hapus|commit|push|merge|perbaiki|deploy|jalankan)\b/.test(s);
}

function asksForGithubFollowUp(input: string, historyRaw: unknown[]): boolean {
  const s = input.toLowerCase().replace(/\s+/g, " ").trim();
  if (!s || /\b(bukan|jangan|tidak|nggak|enggak|tanpa|never|not|batalkan|stop)\b[^,;.!?]{0,35}\b(github|git\s*hub|repo(?:sitori)?|repository|cek|baca|audit|bedah|periksa)\b/.test(s)) return false;
  const recent = historyRaw.slice(-6).map((item) => {
    if (!item || typeof item !== "object") return "";
    const value = (item as Json).text;
    return typeof value === "string" ? value.toLowerCase() : "";
  }).join(" ");
  const hasGithubContext = /\b(github|git\s*hub|repositori|repository|repositories|repo|branch|workflow|commit)\b/.test(recent);
  if (!hasGithubContext) return false;
  const technicalIntent = /\b(audit|bedah(?:in)?|celah(?:nya)?|bug(?:nya)?|kerentanan|kode(?:nya)?|file(?:nya)?|folder|struktur|branch|workflow|commit)\b/.test(s);
  const contextualReference = /\b(repo(?:nya)?|itu|tadi|tersebut|yang)\b/.test(s);
  const inspectionVerb = /\b(cek(?:in)?|baca(?:in|kan)?|lihat|periksa(?:in|kan)?|audit|bedah(?:in)?)\b/.test(s);
  const financialIntent = /\b(saldo|transaksi|pulsa|paket data|token listrik|tagihan|top\s?up|dompet|voucher|redeem|pembayaran|pembelian)\b/.test(s);
  if (financialIntent && !technicalIntent) return false;
  return technicalIntent || (contextualReference && inspectionVerb);
}
function detectAction(input: string): Json | null {
  const s = input.toLowerCase();
  if (/\b(saldo|dompet|top\s?up|isi saldo|transfer|tarik saldo)\b/.test(s)) {
    return { label: "Buka Dompet", target: "wallet" };
  }
  if (
    /\b(pulsa|paket data|pln|token listrik|ewallet|e-wallet|ppob|tagihan)\b/
      .test(s)
  ) return { label: "Buka PPOB", target: "ppob" };
  if (/\b(belanja|belanjaku|kurir|pesanan|sembako)\b/.test(s)) {
    return { label: "Buka Belanjaku", target: "belanjaku" };
  }
  if (/\b(cs|customer service|keluhan|komplain|bantuan admin)\b/.test(s)) {
    return { label: "Hubungi CS", target: "cs" };
  }
  return null;
}

/**
 * Router ringan untuk sapaan dasar agar langsung dibalas instan (<100ms)
 * tanpa memanggil API LLM yang berat.
 */
function fastGreetingReply(input: string): string | null {
  const normalized = input.toLowerCase().replace(/[!.,?~]+/g, "").replace(
    /\s+/g,
    " ",
  ).trim();
  if (!normalized || normalized.length > 36) return null;

  if (/^(assalamu'?alaikum|asalamualaikum|salam)$/.test(normalized)) {
    return "Wa'alaikumussalam! Ada yang bisa **Sahabat DesaPay** bantu hari ini? Bisa tanya soal transaksi, koin, PPOB, atau Belanjaku ya.";
  }
  if (/^(pagi|selamat pagi)$/.test(normalized)) {
    return "Selamat pagi! Semoga harimu lancar. Mau cek transaksi, tukar koin, atau butuh bantuan di DesaPay?";
  }
  if (/^(siang|selamat siang)$/.test(normalized)) {
    return "Selamat siang! Ada yang bisa **Sahabat DesaPay** bantu siang ini?";
  }
  if (/^(sore|selamat sore)$/.test(normalized)) {
    return "Selamat sore! Gimana aktivitas hari ini? Kalau butuh bantuan seputar DesaPay, langsung tulis aja ya.";
  }
  if (/^(malam|selamat malam)$/.test(normalized)) {
    return "Selamat malam! Ada kendala transaksi atau pertanyaan sebelum istirahat?";
  }
  if (
    /^(halo|hallo|hai|hi|hello|hey|hei|ping|p|tes|test|cek|yo|oy|permisi)$/
      .test(normalized)
  ) {
    return "Halo! **Sahabat DesaPay** siap membantu. Mau tanya soal transaksi, cara tukar koin, isi saldo, atau ngobrol santai?";
  }
  if (
    /^(makasih|terima kasih|thanks|thank you|thx|tq|oke makasih|siap makasih)$/
      .test(normalized)
  ) {
    return "Sama-sama! Senang bisa membantu. Kalau ada yang mau ditanyakan lagi, tinggal chat ya.";
  }
  return null;
}

/**
 * Validasi & normalisasi lampiran multimodal (gambar / PDF / dokumen teks).
 */
function parseAttachments(raw: unknown): AttachmentItem[] {
  if (!Array.isArray(raw)) return [];
  const items: AttachmentItem[] = [];
  for (const entry of raw.slice(0, MAX_ATTACHMENTS)) {
    if (!entry || typeof entry !== "object") continue;
    const obj = entry as Json;
    const rawMime = text(obj.mimeType, 80).toLowerCase();
    const mimeType = rawMime === "image/jpg" ? "image/jpeg" : rawMime;
    if (!ALLOWED_MIME_TYPES.has(mimeType)) continue;
    const dataBase64 = typeof obj.dataBase64 === "string"
      ? obj.dataBase64.replace(/^data:[^;]+;base64,/, "").trim()
      : "";
    if (!dataBase64 || dataBase64.length > MAX_ATTACHMENT_BASE64_LEN) continue;
    const name = text(obj.name, 120) || "lampiran";
    items.push({ name, mimeType, dataBase64 });
  }
  return items;
}

function buildUserParts(
  prompt: string,
  attachments: AttachmentItem[],
  webContext: string,
): GeminiPart[] {
  const parts: GeminiPart[] = [];
  const promptBlocks = [prompt];
  if (webContext) {
    promptBlocks.push(
      `\n\n[Hasil pencarian internet terkini — gunakan bila relevan dan sebutkan sumber secara ringkas]:\n${webContext}`,
    );
  }
  for (const att of attachments) {
    if (
      att.mimeType.startsWith("text/")
    ) {
      try {
        const binary = atob(att.dataBase64);
        const bytes = new Uint8Array(binary.length);
        for (let i = 0; i < binary.length; i++) {
          bytes[i] = binary.charCodeAt(i);
        }
        const decodedText = new TextDecoder().decode(bytes).slice(0, 6000);
        promptBlocks.push(
          `\n\n[Isi dokumen "${att.name}"]:\n${decodedText}`,
        );
      } catch {
        // Lewati jika gagal decode teks
      }
    } else {
      parts.push({
        inlineData: {
          mimeType: att.mimeType,
          data: att.dataBase64,
        },
      });
    }
  }
  parts.unshift({ text: promptBlocks.join("") });
  return parts;
}

/**
 * Deteksi apakah pertanyaan butuh pencarian internet terkini (Fase 4).
 */
function shouldSearchWeb(input: string): boolean {
  const s = input.toLowerCase();
  if (
    /\b(saldo|dompet|koin|voucher|desapay|belanjaku|ppob|transaksi terakhir|status transaksi)\b/
      .test(s) &&
    !/\b(berita|terbaru|hari ini|cari di internet|google|browsing|info terkini)\b/
      .test(s)
  ) {
    return false;
  }
  return /\b(berita|terbaru|hari ini|sekarang|terkini|update|cuaca|kurs|harga emas|harga dolar|harga bbm|jadwal|siapa|kapan|cari di internet|browsing|google|info terkini|2025|2026)\b/
    .test(s);
}

/**
 * Pencarian internet gratis menggunakan Tavily AI (jika TAVILY_API_KEY ada)
 * atau fallback ke Jina AI Search (s.jina.ai).
 */
async function webSearch(query: string): Promise<WebSource[]> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort("search_timeout"), WEB_SEARCH_TIMEOUT_MS);
  try {
    if (TAVILY_API_KEY) {
      const res = await fetch("https://api.tavily.com/search", {
        method: "POST",
        signal: controller.signal,
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          api_key: TAVILY_API_KEY,
          query: query.slice(0, 200),
          search_depth: "basic",
          max_results: 4,
          include_answer: true,
        }),
      });
      if (res.ok) {
        const data = await res.json() as Json;
        const results = Array.isArray(data.results) ? data.results as Json[] : [];
        return results
          .map((r) => ({
            title: text(r.title, 120),
            url: text(r.url, 300),
            snippet: text(r.content, 280),
          }))
          .filter((r) => r.title && r.url);
      }
    }

    // Fallback gratis via Jina AI Search
    const jinaUrl = `https://s.jina.ai/${encodeURIComponent(query.slice(0, 180))}`;
    const headers: Record<string, string> = {
      accept: "application/json",
      "x-return-format": "markdown",
    };
    if (JINA_API_KEY) headers.authorization = `Bearer ${JINA_API_KEY}`;
    const res = await fetch(jinaUrl, { signal: controller.signal, headers });
    if (!res.ok) return [];
    const data = await res.json() as Json;
    const list = Array.isArray(data.data) ? data.data as Json[] : [];
    return list.slice(0, 4).map((r) => ({
      title: text(r.title, 120),
      url: text(r.url, 300),
      snippet: text(r.description || r.content, 280),
    })).filter((r) => r.title && r.url);
  } catch {
    return [];
  } finally {
    clearTimeout(timer);
  }
}

/**
 * Aturan & konteks read-only DesaPay (strictly scoped by authenticated uid).
 * Aman jika sebagian tabel/kolom belum dimigrasi di environment tertentu.
 */
async function buildDesapayContext(uid: string, prompt: string): Promise<string> {
  if (!db) return "";
  const s = prompt.toLowerCase();
  const wantsData = /\b(saldo|dompet|koin|coin|transaksi|riwayat|terakhir|pending|unknown|refund|voucher|redeem|antrean|fifo|pesanan|belanjaku|ppob)\b/.test(s);
  if (!wantsData) return "";

  const lines: string[] = [
    "Aturan resmi DesaPay:",
    "- Antrean Redeem Voucher FIFO: penukaran voucher koin diproses berurutan berdasarkan waktu pengajuan paling awal (First-In, First-Out).",
    "- Aturan Auto-Refund PENDING/UNKNOWN: transaksi PPOB berstatus PENDING atau UNKNOWN akan direkonsiliasi otomatis oleh sistem. Jika hasil akhir gagal, saldo/koin akan dikembalikan (auto-refund) ke akun pengguna.",
  ];

  try {
    if (/\b(saldo|dompet|koin|coin)\b/.test(s)) {
      const { data: wallet } = await db
        .from("coin_wallets")
        .select("balance, updated_at")
        .eq("user_id", uid)
        .maybeSingle();
      if (wallet) {
        lines.push(`Data read-only Koin user: saldo = ${wallet.balance ?? 0} koin (diperbarui: ${wallet.updated_at ?? "-"}).`);
      }
    }
    if (/\b(transaksi|riwayat|terakhir|pending|unknown|refund|ppob)\b/.test(s)) {
      const { data: txs } = await db
        .from("ppob_transactions")
        .select("ref_id, product_name, status, amount, created_at")
        .eq("user_id", uid)
        .order("created_at", { ascending: false })
        .limit(3);
      if (Array.isArray(txs) && txs.length > 0) {
        lines.push("3 transaksi PPOB terakhir user (read-only):");
        for (const tx of txs) {
          lines.push(`- ${tx.product_name ?? "Produk"} | ref=${tx.ref_id ?? "-"} | status=${tx.status ?? "-"} | nominal=Rp${tx.amount ?? 0}`);
        }
      }
    }
    if (/\b(voucher|redeem|antrean|fifo)\b/.test(s)) {
      const { data: queue } = await db
        .from("coin_voucher_redemptions")
        .select("id, voucher_code, status, created_at")
        .eq("user_id", uid)
        .order("created_at", { ascending: false })
        .limit(3);
      if (Array.isArray(queue) && queue.length > 0) {
        lines.push("Antrean redeem voucher FIFO terakhir user (read-only):");
        for (const q of queue) {
          lines.push(`- status=${q.status ?? "-"} | waktu=${q.created_at ?? "-"}`);
        }
      }
    }
  } catch {
    // Jika tabel belum tersedia di staging/env tertentu, tetap lanjutkan dengan aturan resmi
  }

  return lines.join("\n");
}

function detectEscalation(prompt: string): Json | null {
  const s = prompt.toLowerCase();
  const urgent = /\b(gagal|nyangkut|pending|unknown|refund|saldo terpotong|tidak masuk|belum masuk|komplain|keluhan|cs|customer service|admin|mendesak|darurat|penipuan|lapor)\b/.test(s);
  if (!urgent) return null;
  const summary = `Halo CS DesaPay, saya butuh bantuan terkait kendala: "${prompt.slice(0, 180)}"`;
  return {
    label: "Eskalasi ke WhatsApp CS",
    summary,
  };
}

function estimateTokens(s: string): number {
  return Math.max(1, Math.ceil(s.length / 4));
}

function buildSystemInstruction(tone: string, desapayContext = ""): string {
  const toneText = tone === "solutif"
    ? "solutif dan langsung memberi langkah praktis"
    : tone === "seimbang"
    ? "ramah, rapi, dan seimbang"
    : "santai, hangat, akrab, dan sopan";
  const base = `Kamu Sahabat DesaPay, asisten AI yang cerdas, natural, teliti, dan membantu pengguna. Gunakan bahasa Indonesia ${toneText}, ikuti gaya bahasa pengguna secara wajar tanpa berlebihan. Jawab inti pertanyaan terlebih dahulu; hindari pembukaan panjang, basa-basi berulang, dan format kaku. Sesuaikan panjang jawaban dengan kebutuhan: singkat untuk pertanyaan sederhana, mendalam untuk soal teknis. Untuk matematika, algoritma, dan pemrograman, periksa konsistensi rumus, batasan, kompleksitas, dan kode; jangan menyebut solusi optimal/siap submit jika belum benar-benar lengkap atau teruji. Jika ada bagian yang belum pasti atau kode hanya ilustrasi, katakan dengan jujur. Jangan mengarang hasil pengujian, akses, atau fakta. Gunakan Markdown seperlunya, bukan sebagai hiasan. Jangan menyisipkan promosi, ajakan Top Up/PPOB/Belanjaku, atau penawaran produk dalam jawaban umum. Sebut fitur DesaPay hanya jika pengguna bertanya tentangnya atau fitur itu benar-benar diperlukan untuk menyelesaikan permintaan. Jika ada hasil pencarian, rangkum akurat dan sertakan sumber. Jika pengguna mengunggah dokumen/gambar, baca dengan teliti. Jangan meminta PIN, OTP, password, atau rahasia akun. Jangan tampilkan proses berpikir internal; berikan jawaban dan alasan ringkas yang relevan.`;
  return desapayContext ? `${base}\n\n${desapayContext}` : base;
}

function linkAbortSignals(
  parent: AbortSignal | undefined,
  timeoutMs: number,
): { signal: AbortSignal; cleanup: () => void } {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort("timeout"), timeoutMs);
  const onParentAbort = () => controller.abort("client_abort");
  if (parent) {
    if (parent.aborted) controller.abort("client_abort");
    else parent.addEventListener("abort", onParentAbort, { once: true });
  }
  return {
    signal: controller.signal,
    cleanup: () => {
      clearTimeout(timer);
      if (parent) parent.removeEventListener("abort", onParentAbort);
    },
  };
}

function reasoningConfig(model: string, effort: string): Json | null {
  const selected = ["minimal", "low", "high"].includes(effort) ? effort : "minimal";
  // Hydrogen accepts LOW/MEDIUM/HIGH/XHIGH, not MINIMAL.
  if (/gemini-4-hydrogen/i.test(model)) {
    return { thinkingLevel: selected === "high" ? "HIGH" : "LOW" };
  }
  const level = selected === "high" ? "HIGH" : selected === "low" ? "LOW" : "MINIMAL";
  // Gemini 3/4 and other supported Gemini families use thinkingLevel.
  if (/gemini-(?:3|4|helium|neon|argon|carbon)/i.test(model)) {
    return { thinkingLevel: level };
  }
  // Gemini 2.5 uses thinkingBudget instead of thinkingLevel.
  if (/gemini-2\.5/i.test(model)) {
    return { thinkingBudget: selected === "high" ? 8192 : selected === "low" ? 1024 : 0 };
  }
  return null;
}
async function geminiRequest(
  model: string,
  userParts: GeminiPart[],
  history: HistoryItem[],
  tone: string,
  maxOutputTokens: number,
  streaming: boolean,
  signal?: AbortSignal,
  desapayContext = "",
  reasoningEffort = "minimal",
): Promise<Response> {
  const action = streaming ? "streamGenerateContent?alt=sse" : "generateContent";
  const url =
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:${action}`;
  const contents = [...history, { role: "user", parts: userParts }];
  const systemText = buildSystemInstruction(tone, desapayContext);
  const baseConfig = { temperature: 0.7, maxOutputTokens };
  const thinking = reasoningConfig(model, reasoningEffort);
  const generationConfig: Json = { ...baseConfig };
  if (thinking) generationConfig.thinkingConfig = thinking;
  return await fetch(url, {
    method: "POST",
    signal,
    headers: {
      "content-type": "application/json",
      "x-goog-api-key": GEMINI_API_KEY,
    },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: systemText }] },
      contents,
      generationConfig,
    }),
  });
}


const GITHUB_FUNCTIONS = [
 {name:"github_list_repos",description:"List GitHub repositories.",parameters:{type:"OBJECT",properties:{visibility:{type:"STRING"},per_page:{type:"INTEGER"}}}},
 {name:"github_list_files",description:"List exact file and folder paths in a repository. Omit path for the root, or provide a folder path. Use before reading; never guess paths.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},path:{type:"STRING"},ref:{type:"STRING"}},required:["repo"]}},
 {name:"github_read_file",description:"Read a UTF-8 text file using its exact path. Use github_list_files first; do not use on folders or binary files.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},path:{type:"STRING"},ref:{type:"STRING"}},required:["repo","path"]}},
 {name:"github_create_or_update_file",description:"Create or update a file.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},path:{type:"STRING"},content:{type:"STRING"},message:{type:"STRING"},branch:{type:"STRING"}},required:["repo","path","content","message"]}},
 {name:"github_create_branch",description:"Create branch.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},branch:{type:"STRING"},base:{type:"STRING"}},required:["repo","branch"]}},
 {name:"github_create_pr",description:"Create pull request.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},title:{type:"STRING"},body:{type:"STRING"},head:{type:"STRING"},base:{type:"STRING"}},required:["repo","title","head","base"]}},
 {name:"github_trigger_workflow",description:"Dispatch workflow.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},workflow:{type:"STRING"},ref:{type:"STRING"},inputs:{type:"OBJECT"}},required:["repo","workflow","ref"]}}
];
const GOOGLE_FUNCTIONS = [
 {name:"google_drive_list_files",description:"Search or list files in the connected Google Drive. Use query as a Drive search expression when provided.",parameters:{type:"OBJECT",properties:{query:{type:"STRING"}}}},
 {name:"google_calendar_list_events",description:"List upcoming events in the connected Google Calendar.",parameters:{type:"OBJECT",properties:{}}},
 {name:"google_gmail_list_messages",description:"Search and list messages in the connected Gmail inbox. Use a Gmail search query such as from:, subject:, or newer_than: when useful.",parameters:{type:"OBJECT",properties:{query:{type:"STRING"}}}},
 {name:"google_gmail_get_message",description:"Read one email message from the connected Gmail account using its message ID.",parameters:{type:"OBJECT",properties:{messageId:{type:"STRING"}},required:["messageId"]}}
];
const SUPABASE_FUNCTIONS = [
 {name:"supabase_connection_status",description:"Check whether the user's Supabase OAuth connection is active, which project is selected, and which permissions are granted. Does not run SQL.",parameters:{type:"OBJECT",properties:{}}},
 {name:"supabase_list_tables",description:"List tables and columns in the user-connected Supabase project.",parameters:{type:"OBJECT",properties:{}}},
 {name:"supabase_read_sql",description:"Execute a read-only SELECT query in the user-connected Supabase project. Max 200 rows.",parameters:{type:"OBJECT",properties:{query:{type:"STRING"}},required:["query"]}},
 {name:"supabase_write_sql",description:"Prepare a database change (INSERT, UPDATE, DELETE, CREATE TABLE/INDEX, ALTER TABLE). Never execute without returning the approval preview to the user. Call only when the user explicitly asks to change their connected database.",parameters:{type:"OBJECT",properties:{query:{type:"STRING"}},required:["query"]}}
];
const PLUGIN_FUNCTIONS = [...GITHUB_FUNCTIONS,...GOOGLE_FUNCTIONS,...SUPABASE_FUNCTIONS];
function asksForSupabase(input:string):boolean {
 const s=input.toLowerCase().trim();
 // Raw SQL sent directly by the user (e.g. SELECT * FROM public.health_probe)
 // must enter the Supabase connector even when the word "Supabase" is absent.
 const sqlStatement = /(?:^|[;\s])(select|with|insert|update|delete|create|alter|drop|truncate|grant|revoke)\s+(?:[\s\S]{1,20})/i.test(s);
 const qualifiedTable = /\b(?:from|join|into|update|table)\s+[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*\b/i.test(s);
 return /\b(supabase|database|basis data|tabel|table|query sql|sql|postgres|postgre|log database)\b/.test(s) || sqlStatement || qualifiedTable;
}
function requestedGoogleService(input: string): string {
 const value=input.toLowerCase();
 if(/\b(gmail|email|e-mail|kotak masuk|inbox|surat elektronik)\b/.test(value)) return "gmail";
 if(/\b(google drive|drive|file di drive|berkas di drive)\b/.test(value)) return "drive";
 if(/\b(google calendar|calendar|kalender|agenda)\b/.test(value)) return "calendar";
 return "";
}
function waitForGeminiRetry(delayMs:number,signal?:AbortSignal|null):Promise<void>{
 return new Promise((resolve,reject)=>{
  if(signal?.aborted){reject(signal.reason??new Error("request_aborted"));return;}
  const onAbort=()=>{clearTimeout(timer);reject(signal?.reason??new Error("request_aborted"));};
  const timer=setTimeout(()=>{signal?.removeEventListener("abort",onAbort);resolve();},delayMs);
  signal?.addEventListener("abort",onAbort,{once:true});
 });
}
async function fetchGeminiWithRetry(input:RequestInfo|URL,init:RequestInit):Promise<Response>{
 const retryable=new Set([429,500,502,503,504]);
 const parentSignal=init.signal;
 for(let attempt=0;attempt<3;attempt++){
  if(parentSignal?.aborted)throw parentSignal.reason??new Error("request_aborted");
  let result:Response;
  const attemptSignal=AbortSignal.any([
   ...(parentSignal?[parentSignal]:[]),
   AbortSignal.timeout(GEMINI_REQUEST_TIMEOUT_MS),
  ]);
  try{
   result=await fetch(input,{...init,signal:attemptSignal});
  }catch(error){
   if(parentSignal?.aborted)throw parentSignal.reason??error;
   if(attempt===2){
    console.error("plugin_gemini_request_failed",{attempt:attempt+1,reason:error instanceof Error?error.message:"network_error"});
    throw new Error(attemptSignal.aborted?"gemini_request_timeout":"gemini_network_failed");
   }
   const delayMs=500*(attempt+1);
   console.warn(attemptSignal.aborted?"plugin_gemini_request_timeout":"plugin_gemini_network_retry",{attempt:attempt+1,delay_ms:delayMs});
   await waitForGeminiRetry(delayMs,parentSignal);
   continue;
  }
  if(result.ok||!retryable.has(result.status)||attempt===2)return result;
  const retryAfter=Number(result.headers.get("retry-after")||"");
  const baseDelay=500*(attempt+1);
  const delayMs=Math.min(2000,Number.isFinite(retryAfter)&&retryAfter>0?Math.max(baseDelay,retryAfter*1000):baseDelay);
  try{await result.body?.cancel();}catch{/* Ignore response-body cleanup errors before retry. */}
  console.warn("plugin_gemini_http_retry",{status:result.status,attempt:attempt+1,delay_ms:delayMs});
  await waitForGeminiRetry(delayMs,parentSignal);
 }
 throw new Error("gemini_retry_exhausted");
}
type GithubWriteGuard = { priorModelAttemptedWrite: boolean; currentModelAttemptedWrite: boolean; executedSignatures: Set<string> };
function githubWriteSignature(name:string,args:Json):string{
 const target:Json={};
 for(const key of ["repo","owner","path","file_path","branch","ref","head","base","workflow_id","workflow","inputs"]){
  const value=args[key];
  if(typeof value==="string"||typeof value==="number"||typeof value==="boolean"){
   target[key]=value;
  }else if(key==="inputs"&&value!==null&&typeof value==="object"&&!Array.isArray(value)){
   target[key]=value;
  }
 }
 return name+":"+JSON.stringify(target);
}
async function geminiGithubLoop(model:string,parts:GeminiPart[],history:HistoryItem[],tone:string,maxTokens:number,bearer:string,signal:AbortSignal,reasoningEffort="minimal",progress?:(message:string)=>void,githubWriteGuard?:GithubWriteGuard,githubConnectedContext=false):Promise<Json>{
 const contents:Json[]=[...history,{role:"user",parts}];
 const thinking=reasoningConfig(model,reasoningEffort);
 const generationConfig:Json={temperature:0.3,maxOutputTokens:maxTokens};
 if(thinking) generationConfig.thinkingConfig=thinking;
 progress?.("Menganalisis permintaan dan menyiapkan plugin...");
 for(let i=0;i<6;i++){
  const r=await fetchGeminiWithRetry("https://generativelanguage.googleapis.com/v1beta/models/"+model+":generateContent",{method:"POST",signal,headers:{"content-type":"application/json","x-goog-api-key":GEMINI_API_KEY},body:JSON.stringify({systemInstruction:{parts:[{text:buildSystemInstruction(tone)+(githubConnectedContext ? " GitHub TERHUBUNG untuk pengguna ini. Untuk inspeksi repo atau audit keamanan, gunakan github_list_files lalu github_read_file; jangan meminta tautan repo publik atau kode ditempel jika tool tersedia." : "")+" Untuk STATUS GITHUB, jika owner/repo belum jelas dari riwayat chat, panggil github_list_repos terlebih dahulu dan jangan menebak. For GitHub requests, identify the exact repository using github_list_repos when needed. Before reading any file, call github_list_files to inspect the root or requested folder, then use only an exact path returned by that tool. Never guess file paths. Use github_list_files for folders and github_read_file only for confirmed text files. If GitHub returns 404, inspect the repository and folder again instead of repeating the same path. Use GitHub, Google, and Supabase tools only when explicitly requested. For any question about whether Supabase is connected or which project is selected, call supabase_connection_status first and do not run SQL just to check status. Use supabase_list_tables only when asked to inspect schema, and supabase_read_sql only for explicit read/query requests. When the user explicitly asks to create or modify database objects or data, call supabase_write_sql to prepare the SQL; the app will show a lock-marked approval card and the SQL must not execute until the user approves it. Never try to bypass approval or claim a write succeeded unless the execution result confirms it. Never claim that a tool action succeeded unless its result confirms success. If a plugin is disconnected or permission is missing, explain how to connect it in the Plugin menu."}]},contents,tools:[{functionDeclarations:PLUGIN_FUNCTIONS}],toolConfig:{functionCallingConfig:{mode:"AUTO"}},generationConfig})});
  if(!r.ok){
   const providerBody=(await r.text()).slice(0,700);
   console.error("plugin_gemini_provider_error",{model,status:r.status,body:providerBody});
   throw new Error("gemini_tool_http_"+r.status);
  }
  const data=await r.json() as Json;
  const cand=(Array.isArray(data.candidates)?data.candidates[0]:null) as Json|null;
  const content=cand?.content as Json|undefined;
  const p=Array.isArray(content?.parts)?content.parts as Json[]:[];
  const calls=p.filter(x=>!!(x as Json).functionCall) as Json[];
  if(!calls.length){
   // Compatibility bridge for a known read-only GitHub command emitted as plain JSON text.
   const rawText=p.filter(x=>typeof x.text==="string").map(x=>String(x.text)).join("\n").trim();
   const jsonText=rawText.replace(/^```(?:json)?\s*/i,"").replace(/\s*```$/,"").trim();
   try{
    const envelope=JSON.parse(jsonText) as Json;
    if(envelope.command==="github.get_repo_contents" && envelope.arguments && typeof envelope.arguments==="object"){
     const a=envelope.arguments as Json;
     const owner=text(a.owner,100), repository=text(a.repo,100);
     const repo=owner && repository ? owner+"/"+repository : text(a.repo,200);
     const repoParts=repo.split("/");
     if(repoParts.length!==2 || !repoParts[0] || !repoParts[1]) throw new Error("invalid_repo_in_github_json_command");
     progress?.("Menjalankan perintah GitHub dan membaca daftar file...");
     const toolSignal=AbortSignal.any([signal,AbortSignal.timeout(18000)]);
     const tr=await fetch(SUPABASE_URL+"/functions/v1/github-executor",{method:"POST",signal:toolSignal,headers:{"content-type":"application/json","authorization":"Bearer "+bearer},body:JSON.stringify({name:"github_list_files",args:{repo,path:typeof a.path==="string"?a.path:"",ref:typeof a.ref==="string"?a.ref:undefined}})});
     const result=await tr.json() as Json;
     if(!tr.ok) throw new Error(String(result.message||result.error||"github_tool_http_"+tr.status));
     const payload=result.result && typeof result.result==="object" ? result.result as Json : {};
     const entries=Array.isArray(payload.entries)?payload.entries as Json[]:[];
     const listing=entries.slice(0,100).map(entry=>{
      const e=entry as Json;
      return "- "+text(e.name,180)+" ("+text(e.type,30)+") — "+text(e.path,300);
     }).join("\n");
     const answer="Berhasil membaca GitHub `"+repo+"` pada folder `"+(text(payload.path,300)||".")+"`.\n\n"+(listing||"Folder kosong atau tidak ada entri yang dikembalikan.");
     console.info("github_json_command_executed",{tool:"github_list_files",repo,path:text(a.path,300),entries:entries.length});
     return {candidates:[{content:{parts:[{text:answer}]}}],usageMetadata:data.usageMetadata||{}};
    }
   }catch(error){
    if(error instanceof Error && error.message!=="Unexpected end of JSON input") console.warn("github_json_command_bridge_failed",{reason:error.message.slice(0,160)});
   }
   return data;
  }
  contents.push(content!);
  const resultParts:Json[]=[];
  for(const x of calls){
   const call=x.functionCall as Json; const name=text(call.name,80);
   const args=call.args&&typeof call.args==="object"?call.args as Json:{};
   try{

    const writeActions=new Set(["github_create_or_update_file","github_create_branch","github_create_pr","github_trigger_workflow"]);
    if(writeActions.has(name)){
      const signature=githubWriteSignature(name,args);
      if(githubWriteGuard?.priorModelAttemptedWrite===true){
        resultParts.push({functionResponse:{name,response:{error:"write_blocked_after_previous_model_attempt"}}});
        continue;
      }
      if(githubWriteGuard?.executedSignatures.has(signature)){
        resultParts.push({functionResponse:{name,response:{error:"duplicate_write_signature_blocked"}}});
        continue;
      }
      if(githubWriteGuard){githubWriteGuard.executedSignatures.add(signature);githubWriteGuard.currentModelAttemptedWrite=true;}
    }
    const google=name.startsWith("google_");
    const supabase=name.startsWith("supabase_");
    progress?.(google ? "Mengambil data dari layanan Google..." : supabase ? "Memeriksa database Supabase..." : "Menjalankan alat GitHub...");
    let endpoint=SUPABASE_URL+"/functions/v1/github-executor";
    let body:Json={name,args};
    if(supabase){
      endpoint=SUPABASE_URL+"/functions/v1/supabase-user-connector";
      const action=name==="supabase_connection_status"?"status":name==="supabase_list_tables"?"list_tables":name==="supabase_write_sql"?"prepare_write":"execute_sql";
      body={action,...(args||{})};
    } else if(google){
      endpoint=SUPABASE_URL+"/functions/v1/google-executor";
      const service=name.startsWith("google_drive_")?"drive":name.startsWith("google_calendar_")?"calendar":"gmail";
      const action=name==="google_drive_list_files"?"list_files":name==="google_calendar_list_events"?"list_events":name==="google_gmail_get_message"?"get_message":"list_messages";
      body={service,action,...args};
    }
    // Isolate each plugin call: a slow Supabase/GitHub endpoint must not abort the whole AI turn.
    const toolSignal=AbortSignal.any([signal,AbortSignal.timeout(18000)]);
    const tr=await fetch(endpoint,{method:"POST",signal:toolSignal,headers:{"content-type":"application/json","authorization":"Bearer "+bearer},body:JSON.stringify(body)});
    const td=await tr.json() as Json;
    if(tr.ok && supabase && name==="supabase_write_sql" && td.approval_required===true){
      return {_pendingSupabaseApproval:td};
    }
    if(tr.ok){
      resultParts.push({functionResponse:{name,response:td}});
    }else{
      const reason=String(td.message||td.error||(google?"google_tool_failed":supabase?"supabase_tool_failed":"github_tool_failed"));
      console.warn("plugin_tool_http_error",{tool:name,status:tr.status,reason:reason.slice(0,180)});
      resultParts.push({functionResponse:{name,response:{error:reason,http_status:tr.status}}});
    }
   }catch(e){
    const reason=e instanceof Error?e.message:"plugin_tool_failed";
    console.warn("plugin_tool_call_failed",{tool:name,reason:reason.slice(0,180)});
    resultParts.push({functionResponse:{name,response:{error:reason}}});
   }
  }
  contents.push({role:"user",parts:resultParts});
 }
 throw new Error("plugin_tool_call_limit_exceeded");
}

function isImageGenerationRequest(input: string, history: HistoryItem[] = []): boolean {
  const s = input.toLowerCase();
  const explicitRequest = /\b(buatkan|buat|bikinkan|bikin|hasilkan|generate|ciptakan|desainkan|rancang|gambarkan|render)\b.{0,90}\b(gambar|image|ilustrasi|poster|spanduk|banner|logo|cover|wallpaper|foto)\b/.test(s)
    || /\b(gambar|image|ilustrasi|poster|spanduk|banner|logo|cover|wallpaper|foto)\b.{0,70}\b(buatkan|buat|bikinkan|bikin|hasilkan|generate|ciptakan|desainkan|rancang)\b/.test(s);
  const recentImageWasGenerated = history.slice(-8).some((item) =>
    (item.role === "model" || item.role === "assistant") &&
    (item.parts || []).some((part) => "text" in part && /ini gambar yang kamu minta|gambar berhasil dibuat/i.test(part.text || ""))
  );
  const imageRevisionRequest = /\b(lebih profesional|lebih bagus|lebih menarik|ada hiasan|tambahkan hiasan|tambah hiasan|buat variasi|versi lain|ubah desain|perbaiki desain|perbagus|revisi|hiasan|warna lebih|tulisan lebih)\b/i.test(input);
  return explicitRequest || (recentImageWasGenerated && imageRevisionRequest);
}
function isBannerImageRequest(input: string): boolean {
  return /\\b(banner|spanduk|banner toko|banner warung|papan nama|signage|flyer|poster)\\b/i.test(input);
}
function bannerDimensions(input: string): { width: number; height: number } {
  return isBannerImageRequest(input)
    ? { width: 1600, height: 900 }
    : { width: 1024, height: 1024 };
}
function fallbackImagePrompt(input: string): string {
  const original = input.trim().slice(0, 500);
  return `Create a polished, professional image that follows this request: "${original}". Interpret the request faithfully. If it asks for a banner, sign, poster, or flyer, create a clean flat graphic-design layout in a wide landscape 16:9 composition, not a photograph of a banner installed in a real location. Preserve every requested Indonesian name and visible wording exactly as written, in uppercase and inside quotation marks. Render only the exact requested wording; do not translate, paraphrase, invent extra copy, add pseudo-text, Chinese characters, random letters, or unrelated signage. Use clear typography, strong hierarchy, balanced margins, and high contrast.`;
}
async function geminiImagePrompt(model: string, userPrompt: string, history: HistoryItem[], signal?: AbortSignal): Promise<{ prompt: string; usage: Json }> {
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;
  const tools = [{ functionDeclarations: [{
    name: "generate_image",
    description: "Translate and expand the user's explicit image-generation request into a precise, detailed English visual prompt. For banners, posters, flyers, signs, and shop signage, use professional flat-vector graphic-design layout, clear visual hierarchy, balanced margins, high contrast, and a landscape banner composition unless the user asks otherwise. Identify every exact visible word requested by the user, preserve it verbatim in the original language, convert it to uppercase, and include it in the prompt inside double quotation marks, e.g. text \"WARTEG BERKAH\". Explicitly instruct the image model to render only that exact wording, with correct spelling, no extra letters, no gibberish, and no unrelated signage. Never translate, paraphrase, or invent the requested text. For ordinary illustrations/photos, do not force a banner layout. Call this function only when the user asks to create an image. Do not return prose or a URL.",
    parameters: { type: "OBJECT", properties: { prompt: { type: "STRING", description: "Detailed English image prompt, maximum 900 characters." } }, required: ["prompt"] },
  }] }];
  const contents = [...history.slice(-4), { role: "user", parts: [{ text: userPrompt }] }];
  const res = await fetch(url, {
    method: "POST", signal,
    headers: { "content-type": "application/json", "x-goog-api-key": GEMINI_API_KEY },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: "You are an expert commercial graphic designer and image-prompt engineer. Convert the user's image request into a detailed English prompt while preserving their intent. BANNER/POSTER/SIGN RULES: use a professional flat vector graphic design banner, strong hierarchy, clean composition, readable typography, balanced spacing, and landscape layout unless another ratio is requested. Extract the exact shop/business name and all requested wording from the user's original Indonesian message. Keep those words in Indonesian, uppercase them, and write them literally inside double quotation marks in the prompt, for example text \"WARTEG BERKAH\". Tell the image model to reproduce only that exact text with correct spelling, no translation, no paraphrase, no extra text, no pseudo-letters, and no unrelated signs. If the user gives only a business name, use that name as the main headline; do not fabricate other copy. For non-banner image requests, describe the requested subject/style without adding banner instructions. Call generate_image and do not answer with prose." }] },
      contents, tools,
      toolConfig: { functionCallingConfig: { mode: "ANY", allowedFunctionNames: ["generate_image"] } },
      generationConfig: { temperature: 0.4, maxOutputTokens: 512 },
    }),
  });
  if (!res.ok) throw new Error(`image_prompt_model_http_${res.status}`);
  const data = await res.json() as Json;
  const candidates = Array.isArray(data.candidates) ? data.candidates as Json[] : [];
  const content = candidates[0]?.content && typeof candidates[0].content === "object" ? candidates[0].content as Json : {};
  const parts = Array.isArray(content.parts) ? content.parts as Json[] : [];
  const part = parts.find((x) => x && typeof x === "object" && (x as Json).functionCall) as Json | undefined;
  const call = part?.functionCall && typeof part.functionCall === "object" ? part.functionCall as Json : {};
  const args = call.args && typeof call.args === "object" ? call.args as Json : {};
  const prompt = text(args.prompt, 900);
  if (call.name !== "generate_image" || prompt.length < 8) throw new Error("image_prompt_tool_call_missing");
  return { prompt, usage: data.usageMetadata && typeof data.usageMetadata === "object" ? data.usageMetadata as Json : {} };
}
async function cloudflareImageData(prompt: string, signal?: AbortSignal, dimensions: { width: number; height: number } = { width: 1024, height: 1024 }): Promise<string> {
  const accountId = Deno.env.get("CLOUDFLARE_ACCOUNT_ID") || "";
  const apiToken = Deno.env.get("CLOUDFLARE_API_TOKEN") || "";
  if (!accountId || !apiToken) throw new Error("cloudflare_image_not_configured");
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 110000);
  const onAbort = () => controller.abort();
  signal?.addEventListener("abort", onAbort, { once: true });
  try {
    const res = await fetch(`https://api.cloudflare.com/client/v4/accounts/${accountId}/ai/run/@cf/leonardo/lucid-origin`, {
      method: "POST", signal: controller.signal,
      headers: { "authorization": `Bearer ${apiToken}`, "content-type": "application/json" },
      body: JSON.stringify({
        prompt: prompt.slice(0, 2048),
        width: dimensions.width,
        height: dimensions.height,
        guidance: 7.5,
        num_steps: 30,
      }),
    });
    const data = await res.json() as Json;
    if (!res.ok || data.success === false) {
      const errors = Array.isArray(data.errors) ? data.errors as Json[] : [];
      throw new Error(text(errors[0]?.message, 240) || `cloudflare_image_http_${res.status}`);
    }
    const result = data.result && typeof data.result === "object" ? data.result as Json : data;
    const image = text(result.image, 12_000_000);
    if (!image) throw new Error("cloudflare_image_empty_response");
    return `data:image/png;base64,${image}`;
  } finally {
    clearTimeout(timeout);
    signal?.removeEventListener("abort", onAbort);
  }
}

function visibleAnswer(payload: Json): string {
  const candidates = Array.isArray(payload.candidates)
    ? payload.candidates as Json[]
    : [];
  const content = candidates[0]?.content &&
      typeof candidates[0].content === "object"
    ? candidates[0].content as Json
    : {};
  const parts = Array.isArray(content.parts) ? content.parts as Json[] : [];
  return parts
    .filter((part) =>
      part && typeof part === "object" &&
      !(part as Json).thought && typeof (part as Json).text === "string"
    )
    .map((part) => String((part as Json).text).slice(0, 4000))
    .join("");
}

function formatSseEvent(event: string, data: unknown): string {
  return `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return response(request, { ok: true });
  if (!["GET", "POST"].includes(request.method)) {
    return response(request, { error: "method_not_allowed" }, 405);
  }
  const bearer =
    request.headers.get("authorization")?.match(/^Bearer\s+(.+)$/i)?.[1] || "";
  const claims = await verifyFirebaseIdToken(bearer);
  if (!claims) return response(request, { error: "unauthorized" }, 401);
  const uid = text(claims.sub, 128);
  if (!uid) return response(request, { error: "unauthorized" }, 401);

  try {
    const cfg = await config();
    if (request.method === "GET") {
      if (await adminAllowed(claims as Json)) {
        return response(request, { config: cfg });
      }
      const date = new Date(Date.now() + 7 * 60 * 60 * 1000).toISOString()
        .slice(0, 10);
      const { data } = await db!.from("ai_chat_quotas").select("used_count")
        .eq("user_id", uid).eq("quota_date", date).maybeSingle();
      const limit = int(cfg.daily_limit, 20, 0, 500);
      const used = int(data?.used_count, 0, 0, 100000);
      return response(request, {
        enabled: cfg.enabled === true,
        dailyLimit: limit,
        used,
        remaining: Math.max(0, limit - used),
        maxContextMessages: MAX_CONTEXT_MESSAGES,
        defaultTone: text(cfg.default_tone, 20),
        maintenanceMessage: text(cfg.maintenance_message, 240),
      });
    }

    let body: Json;
    try {
      body = await request.json() as Json;
    } catch {
      return response(request, { error: "invalid_json" }, 400);
    }

    if (body.action === "admin_config") {
      if (!await adminAllowed(claims as Json)) {
        return response(request, { error: "forbidden" }, 403);
      }
      return response(request, {
        config: await adminConfigUpdate(
          body.config && typeof body.config === "object"
            ? body.config as Json
            : {},
        ),
      });
    }

    if (cfg.enabled !== true) {
      return response(request, {
        error: "maintenance",
        message: text(cfg.maintenance_message, 240),
      }, 503);
    }

    const attachments = parseAttachments(body.attachments);
    const rawPrompt = text(body.message, 600);
    const prompt = rawPrompt ||
      (attachments.length > 0
        ? "Tolong baca dan jelaskan isi lampiran ini dengan ringkas dan jelas."
        : "");
    if (!prompt) return response(request, { error: "message_required" }, 400);
    if (typeof body.message === "string" && body.message.length > 600) {
      return response(request, { error: "message_too_long" }, 413);
    }

    const wantsStream = body.stream === true ||
      (request.headers.get("accept") || "").includes("text/event-stream");

    // 1. Fast Greeting Router — lewati jika ada lampiran file/foto
    const instantReply = attachments.length === 0
      ? fastGreetingReply(prompt)
      : null;
    if (instantReply) {
      const date = new Date(Date.now() + 7 * 60 * 60 * 1000).toISOString()
        .slice(0, 10);
      const { data: qData } = await db!.from("ai_chat_quotas").select(
        "used_count",
      ).eq("user_id", uid).eq("quota_date", date).maybeSingle();
      const limit = int(cfg.daily_limit, 20, 0, 500);
      const used = int(qData?.used_count, 0, 0, 100000);
      const remaining = Math.max(0, limit - used);
      const action = detectAction(prompt);

      if (wantsStream) {
        const encoder = new TextEncoder();
        const stream = new ReadableStream<Uint8Array>({
          start(controller) {
            controller.enqueue(
              encoder.encode(formatSseEvent("delta", { text: instantReply })),
            );
            controller.enqueue(
              encoder.encode(
                formatSseEvent("done", {
                  reply: instantReply,
                  remaining,
                  used,
                  action,
                  fast: true,
                  sources: [],
                  usage: { inputTokens: 0, outputTokens: 0 },
                }),
              ),
            );
            controller.close();
          },
        });
        return sseResponse(request, stream);
      }

      return response(request, {
        reply: instantReply,
        remaining,
        used,
        action,
        fast: true,
        sources: [],
        usage: { inputTokens: 0, outputTokens: 0 },
      });
    }

    const modelChain = configuredModelChain(cfg);
    if (!modelChain.length) {
      return response(request, { error: "ai_model_not_configured", message: "Belum ada ID model. Atur daftar model di Admin Dashboard." }, 503);
    }

    if (!GEMINI_API_KEY) {
      return response(request, {
        error: "ai_not_configured",
        message: "Layanan AI belum dikonfigurasi oleh admin.",
      }, 503);
    }

    const maxContext = int(cfg.max_context_messages, MAX_CONTEXT_MESSAGES, 1, 12);
    const historyRaw = Array.isArray(body.history)
      ? body.history.slice(-maxContext)
      : [];
    const history: HistoryItem[] = historyRaw.flatMap((item) => {
      if (!item || typeof item !== "object") return [];
      const role = (item as Json).role === "model" ? "model" : "user";
      const content = text((item as Json).text, 600);
      return content ? [{ role, parts: [{ text: content }] }] : [];
    });

    const inputEstimate = estimateTokens(
      [
        ...history.map((x) =>
          "text" in x.parts[0] ? x.parts[0].text : ""
        ),
        prompt,
      ].join("\n"),
    ) + attachments.length * 120;

    const limit = int(cfg.daily_limit, 20, 0, 500);
    const { data: quota, error: quotaError } = await db!.rpc(
      "consume_ai_chat_quota",
      {
        p_user_id: uid,
        p_daily_limit: limit,
        p_input_tokens_est: inputEstimate,
      },
    );
    if (quotaError) throw new Error("quota_service_unavailable");
    if (!quota?.allowed) {
      return response(request, {
        error: "quota_exhausted",
        message:
          "Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!",
        remaining: 0,
        used: quota?.used_count ?? limit,
      }, 429);
    }

    const outputLimit = int(cfg.free_max_output_tokens ?? cfg.max_output_tokens, MAX_OUTPUT_TOKENS, 64, 1000000);
    const tone = text(body.tone, 20) || text(cfg.default_tone, 20);
    const reasoningEffort = ["minimal", "low", "high"].includes(text(body.reasoningEffort, 12).toLowerCase())
      ? text(body.reasoningEffort, 12).toLowerCase()
      : "minimal";
    const action = detectAction(prompt);
    const needWeb = attachments.length === 0 && shouldSearchWeb(prompt);
    const configuredTiers = Array.isArray(cfg.tiers) ? cfg.tiers as Json[] : [];
    const githubAgentEnabled = configuredTiers.some((tier) =>
      tier && typeof tier === "object" &&
      (tier as Json).paid !== true &&
      (tier as Json).agent_mode === true
    );
    const useGithubTools = githubAgentEnabled && (asksForGithubAction(prompt) || asksForGithubFollowUp(prompt, historyRaw));
    const googleService = githubAgentEnabled ? requestedGoogleService(prompt) : "";
    // Supabase is an independent Plugin Hub connector; it must not depend on
    // the GitHub agent tier flag, otherwise every Supabase request is silently
    // routed to plain Gemini and no connector request appears in Edge logs.
    const supabaseRequest = asksForSupabase(prompt);
    let githubConnected = false;
    if (useGithubTools) {
      const {data:githubIntegration,error:githubIntegrationError}=await db!.from("user_integrations").select("is_active").eq("user_id",uid).eq("provider","github").maybeSingle();
      if(githubIntegrationError)throw new Error("github_connection_check_failed");
      githubConnected=githubIntegration?.is_active===true;
    }
    const usePluginTools = (
      (githubAgentEnabled && ((useGithubTools && githubConnected) || googleService.length > 0)) ||
      supabaseRequest
    );

    // Status Supabase diverifikasi langsung di Edge sebelum model menjawab.
    // Ini mencegah model menyimpulkan "belum terhubung" dari riwayat percakapan lama.
    let supabaseStatusContext = "";
    if (supabaseRequest) {
      const statusSignal = AbortSignal.any([request.signal, AbortSignal.timeout(12000)]);
      const statusResponse = await fetch(SUPABASE_URL + "/functions/v1/supabase-user-connector", {
        method: "POST",
        signal: statusSignal,
        headers: { "content-type": "application/json", "authorization": "Bearer " + bearer },
        body: JSON.stringify({ action: "status" }),
      });
      const statusData = await statusResponse.json() as Json;
      if (!statusResponse.ok) {
        console.error("supabase_status_preflight_failed", { status: statusResponse.status, error: text(statusData.error, 120) });
        throw new Error("supabase_status_check_failed_" + statusResponse.status);
      }
      const connected = statusData.connected === true;
      const projectRef = text(statusData.project_ref, 80);
      const readAccess = statusData.database_read === true;
      const writeAccess = statusData.database_write === true;
      console.info("supabase_status_preflight", { connected, project_selected: !!projectRef, database_read: readAccess, database_write: writeAccess });
      supabaseStatusContext = connected
        ? "VERIFIKASI EDGE TERBARU: OAuth Supabase TERHUBUNG. Proyek aktif: " + (projectRef || "BELUM DIPILIH") + ". database_read=" + readAccess + ", database_write=" + writeAccess + ". Jangan menyatakan akun belum terhubung. Jika proyek belum dipilih, jelaskan bahwa pengguna perlu memilih proyek. Jalankan tool yang sesuai untuk permintaan pengguna."
        : "VERIFIKASI EDGE TERBARU: OAuth Supabase BELUM TERHUBUNG. Jangan mengarang hasil query; jelaskan bahwa pengguna perlu menghubungkan akun.";
    }

    if (attachments.length === 0 && isImageGenerationRequest(prompt, history)) {
      let generated: { prompt: string; usage: Json } | null = null;
      let imageModel = "";
      for (const model of modelChain) {
        const { signal, cleanup } = linkAbortSignals(request.signal, MODEL_TIMEOUT_MS);
        try { generated = await geminiImagePrompt(model, prompt, history, signal); imageModel = model; break; }
        catch (error) { console.warn("image_generation_prompt_failed", error); if (request.signal.aborted) break; }
        finally { cleanup(); }
      }
      // Fallback tetap memakai instruksi visual berbahasa Inggris; jangan kirim pesan Indonesia mentah.
      if (!generated) {
        generated = { prompt: fallbackImagePrompt(prompt), usage: {} };
        imageModel = modelChain[0] || "english-prompt-fallback";
      }
      const dimensions = bannerDimensions(prompt);
      const imageData = await cloudflareImageData(generated.prompt, request.signal, dimensions);
      const outputTokens = int(generated.usage.candidatesTokenCount, 0, 0, 1000000);
      await db!.rpc("record_ai_chat_output_usage", { p_user_id: uid, p_output_tokens_est: outputTokens });
      return response(request, {
        reply: "Ini gambar yang kamu minta. Kalau mau, aku bisa bantu buat variasi desain lainnya.",
        imageData, imagePrompt: generated.prompt, imageProvider: "Cloudflare Workers AI", model: imageModel,
        remaining: quota.remaining, used: quota.used_count, action: null,
        usage: { inputTokens: int(generated.usage.promptTokenCount, inputEstimate, 1, 1000000), outputTokens },
      });
    }

    if (wantsStream && usePluginTools) {
      const encoder = new TextEncoder();
      const stream = new ReadableStream<Uint8Array>({
        async start(controller) {
          let closed = false;
          const emit = (event: string, payload: Json) => {
            if (closed) return;
            try { controller.enqueue(encoder.encode(formatSseEvent(event, payload))); }
            catch { closed = true; }
          };
          try {
            emit("status", {message: googleService ? "Memeriksa koneksi Google..." : supabaseRequest ? "Memeriksa koneksi Supabase..." : "Memeriksa koneksi GitHub..."});
            const sources = needWeb ? await webSearch(prompt) : [];
            const webContext = sources.map((source, index) =>
              (index + 1) + ". " + source.title + " (" + source.url + "): " + source.snippet
            ).join("\\n");
            const userParts = buildUserParts(prompt, attachments, webContext);
            if (supabaseStatusContext) userParts.unshift({ text: supabaseStatusContext });
            let payload: Json | null = null;
            let lastPluginError = "";
            const pluginStartedAt = Date.now();
            const pluginDeadline = pluginStartedAt + PLUGIN_TURN_TIMEOUT_MS;
            const githubWriteGuard:GithubWriteGuard={priorModelAttemptedWrite:false,currentModelAttemptedWrite:false,executedSignatures:new Set<string>()};
            for(let modelIndex=0;modelIndex<modelChain.length;modelIndex++){
              const model=modelChain[modelIndex];
              if(modelIndex>0){if(githubWriteGuard.currentModelAttemptedWrite)githubWriteGuard.priorModelAttemptedWrite=true;githubWriteGuard.currentModelAttemptedWrite=false;}
              if (request.signal.aborted) break;
              const remainingMs = pluginDeadline - Date.now();
              if (remainingMs <= 0) {
                lastPluginError = "plugin_tool_loop_timeout";
                break;
              }
              const {signal,cleanup}=linkAbortSignals(request.signal,Math.min(MODEL_TIMEOUT_MS*3,remainingMs));
              try {
                emit("status", {message:"Mengatur tingkat penalaran dan menyiapkan jawaban..."});
                payload=await geminiGithubLoop(
                  model,userParts,history,tone,outputLimit,bearer,signal,reasoningEffort,
                  (message)=>emit("status",{message}),
                  githubWriteGuard,githubConnected,
                );
                break;
              } catch(error) {
                lastPluginError = request.signal.aborted
                  ? "client_abort"
                  : signal.aborted
                  ? "plugin_tool_loop_timeout"
                  : error instanceof Error ? error.message.slice(0,180) : "plugin_tool_failed";
                console.error("plugin_tool_loop_failed",{model,elapsed_ms:Date.now()-pluginStartedAt,reason:lastPluginError});
                if(request.signal.aborted) break;
              } finally { cleanup(); }
            }
            if(request.signal.aborted) return;
            if(payload && payload._pendingSupabaseApproval && typeof payload._pendingSupabaseApproval==="object"){
              emit("approval",payload._pendingSupabaseApproval as Json);
              emit("done",{reply:"SQL sudah disiapkan. Periksa rincian dan berikan izin untuk menjalankannya.",remaining:quota.remaining,used:quota.used_count,action:null,fast:false,sources:[]});
              return;
            }
            const answer=payload?visibleAnswer(payload).trim():"";
            if(!answer) {
              if (lastPluginError === "client_abort") return;
              const timedOut = /timeout|aborted/i.test(lastPluginError);
              const rateLimited = /gemini_tool_http_429/.test(lastPluginError);
              const callLimit = /plugin_tool_call_limit_exceeded/.test(lastPluginError);
              const code = timedOut ? "plugin_tool_timeout" : rateLimited ? "plugin_model_rate_limited" : callLimit ? "plugin_tool_loop_limit" : lastPluginError ? "plugin_tool_failed" : "plugin_ai_unavailable";
              const message = timedOut
                ? "Proses plugin melewati batas waktu. Ini belum tentu masalah koneksi; coba minta pemeriksaan satu repo atau satu file dulu."
                : rateLimited
                ? "Model AI sedang terkena batas permintaan (HTTP 429). Koneksi GitHub tidak otomatis bermasalah; coba model lain atau tunggu kuota pulih."
                : callLimit
                ? "AI terlalu banyak mengulang langkah plugin dan belum menyelesaikan tugas. Coba batasi permintaan ke satu langkah."
                : lastPluginError
                ? "Plugin gagal diproses (" + lastPluginError.slice(0,90) + "). Periksa detailnya di log Edge."
                : "Plugin belum menghasilkan jawaban. Periksa log Edge untuk mengetahui tahap yang gagal.";
              emit("error",{error:code,message});
              return;
            }
            const usage=payload?.usageMetadata&&typeof payload.usageMetadata==="object"?payload.usageMetadata as Json:{};
            const outputTokens=int(usage.candidatesTokenCount,estimateTokens(answer),0,1000000);
            await db!.rpc("record_ai_chat_output_usage",{p_user_id:uid,p_output_tokens_est:outputTokens});
            emit("delta",{text:answer});
            emit("done",{
              reply:answer,remaining:quota.remaining,used:quota.used_count,action,fast:false,sources,
              usage:{inputTokens:int(usage.promptTokenCount,inputEstimate,0,1000000),outputTokens},
            });
          } catch(error) {
            const message=error instanceof Error?error.message:"plugin_request_failed";
            emit("error",{error:message,message:"Terjadi kendala saat menjalankan plugin. Coba lagi ya."});
          } finally {
            if(!closed){closed=true;try{controller.close();}catch{/* Stream already closed. */}}
          }
        },
      });
      return sseResponse(request,stream);
    }

    // 2. Mode Streaming SSE (Real-time kata per kata + keep-alive + timeout + web search)
    if (wantsStream) {
      const encoder = new TextEncoder();
      const decoder = new TextDecoder();

      const stream = new ReadableStream<Uint8Array>({
        async start(controller) {
          let closed = false;
          const enqueue = (chunk: string) => {
            if (closed) return;
            try {
              controller.enqueue(encoder.encode(chunk));
            } catch {
              closed = true;
            }
          };

          const keepAlive = setInterval(() => {
            enqueue(": keepalive\n\n");
          }, KEEPALIVE_INTERVAL_MS);

          try {
            let sources: WebSource[] = [];
            let webContext = "";
            if (needWeb) {
              enqueue(
                formatSseEvent("status", {
                  message: "Mencari informasi terkini di internet...",
                }),
              );
              sources = await webSearch(prompt);
              if (sources.length > 0) {
                webContext = sources
                  .map((s, idx) =>
                    `${idx + 1}. ${s.title} (${s.url}): ${s.snippet}`
                  )
                  .join("\n");
              }
            }

            enqueue(
              formatSseEvent("status", {
                message: attachments.length > 0
                  ? "Menganalisis lampiran..."
                  : "Menghubungkan ke Sahabat DesaPay...",
              }),
            );

            const userParts = buildUserParts(prompt, attachments, webContext);
            let fullAnswer = "";
            let promptTokens = inputEstimate;
            let outputTokens = 0;
            let lastModelStatus = 0;
            let succeeded = false;

            for (const model of modelChain) {
              if (request.signal.aborted) break;
              const { signal, cleanup } = linkAbortSignals(
                request.signal,
                MODEL_TIMEOUT_MS,
              );
              try {
                const upstream = await geminiRequest(
                  model,
                  userParts,
                  history,
                  tone,
                  outputLimit,
                  true,
                  signal,
                  "",
                  reasoningEffort,
                );
                lastModelStatus = upstream.status;
                if (!upstream.ok || !upstream.body) {
                  cleanup();
                  continue;
                }

                const reader = upstream.body.getReader();
                let buffer = "";
                while (true) {
                  const { value, done } = await reader.read();
                  if (done) break;
                  buffer += decoder.decode(value, { stream: true });
                  const lines = buffer.split("\n");
                  buffer = lines.pop() ?? "";
                  for (const rawLine of lines) {
                    const line = rawLine.trim();
                    if (!line.startsWith("data:")) continue;
                    const jsonStr = line.slice(5).trim();
                    if (!jsonStr || jsonStr === "[DONE]") continue;
                    try {
                      const chunkPayload = JSON.parse(jsonStr) as Json;
                      const piece = visibleAnswer(chunkPayload);
                      if (piece) {
                        fullAnswer += piece;
                        enqueue(formatSseEvent("delta", { text: piece }));
                      }
                      const usage = chunkPayload.usageMetadata &&
                          typeof chunkPayload.usageMetadata === "object"
                        ? chunkPayload.usageMetadata as Json
                        : null;
                      if (usage) {
                        promptTokens = int(
                          usage.promptTokenCount,
                          promptTokens,
                          0,
                          1000000,
                        );
                        outputTokens = int(
                          usage.candidatesTokenCount,
                          outputTokens,
                          0,
                          1000000,
                        );
                      }
                    } catch {
                      // Abaikan potongan JSON yang belum lengkap
                    }
                  }
                }
                cleanup();
                if (fullAnswer.trim().length > 0) {
                  succeeded = true;
                  break;
                }
              } catch {
                cleanup();
                if (request.signal.aborted) break;
              }
            }

            if (request.signal.aborted) {
              closed = true;
              return;
            }

            if (!succeeded) {
              enqueue(
                formatSseEvent("error", {
                  error: "model_unavailable",
                  message:
                    "Sahabat sedang sulit tersambung. Coba lagi sebentar ya.",
                  remaining: quota.remaining,
                  modelStatus: lastModelStatus || undefined,
                }),
              );
              return;
            }

            const finalAnswer = fullAnswer.trim();
            const finalOutputTokens = outputTokens > 0
              ? outputTokens
              : estimateTokens(finalAnswer);
            await db!.rpc("record_ai_chat_output_usage", {
              p_user_id: uid,
              p_output_tokens_est: finalOutputTokens,
            });

            enqueue(
              formatSseEvent("done", {
                reply: finalAnswer,
                remaining: quota.remaining,
                used: quota.used_count,
                action,
                fast: false,
                sources,
                usage: {
                  inputTokens: promptTokens,
                  outputTokens: finalOutputTokens,
                },
              }),
            );
          } catch (error) {
            const msg = error instanceof Error
              ? error.message
              : "request_failed";
            enqueue(
              formatSseEvent("error", {
                error: msg,
                message: "Terjadi kendala saat memproses balasan.",
              }),
            );
          } finally {
            clearInterval(keepAlive);
            if (!closed) {
              closed = true;
              try {
                controller.close();
              } catch {
                // Stream sudah ditutup
              }
            }
          }
        },
      });

      return sseResponse(request, stream);
    }

    // 3. Mode Non-Streaming JSON (fallback kompatibilitas)
    const sources = needWeb ? await webSearch(prompt) : [];
    const webContext = sources
      .map((s, idx) => `${idx + 1}. ${s.title} (${s.url}): ${s.snippet}`)
      .join("\n");
    const userParts = buildUserParts(prompt, attachments, webContext);
    if (supabaseStatusContext) userParts.unshift({ text: supabaseStatusContext });

    let payload: Json | null = null;
    let lastModelStatus = 0;
    if(usePluginTools){
      const githubWriteGuard:GithubWriteGuard={priorModelAttemptedWrite:false,currentModelAttemptedWrite:false,executedSignatures:new Set<string>()};
      for(let modelIndex=0;modelIndex<modelChain.length;modelIndex++){
        const model=modelChain[modelIndex];
        if(modelIndex>0){if(githubWriteGuard.currentModelAttemptedWrite)githubWriteGuard.priorModelAttemptedWrite=true;githubWriteGuard.currentModelAttemptedWrite=false;}
        const {signal,cleanup}=linkAbortSignals(request.signal,MODEL_TIMEOUT_MS*3);
        try{payload=await geminiGithubLoop(model,userParts,history,tone,outputLimit,bearer,signal,reasoningEffort,undefined,githubWriteGuard,githubConnected);break;}
        catch(e){lastModelStatus=e instanceof Error?Number(e.message.match(/http_(\\d+)/)?.[1]||0):0;}
        finally{cleanup();}
      }
    }else for (const model of modelChain) {
      const { signal, cleanup } = linkAbortSignals(
        request.signal,
        MODEL_TIMEOUT_MS,
      );
      try {
        const result = await geminiRequest(
          model,
          userParts,
          history,
          tone,
          outputLimit,
          false,
          signal,
          "",
          reasoningEffort,
        );
        lastModelStatus = result.status;
        if (!result.ok) continue;
        const candidatePayload = await result.json() as Json;
        const candidateAnswer = visibleAnswer(candidatePayload);
        if (!candidateAnswer) continue;
        payload = candidatePayload;
        break;
      } catch (error) {
        if (request.signal.aborted) throw error;
      } finally {
        cleanup();
      }
    }

    if (!payload) {
      return response(request, {
        error: "model_unavailable",
        message: "Sahabat sedang sulit tersambung. Coba lagi sebentar ya.",
        remaining: quota.remaining,
        modelStatus: lastModelStatus || undefined,
      }, 503);
    }
    const answer = visibleAnswer(payload).trim();
    if (!answer) {
      return response(request, {
        error: "empty_model_response",
        message: "Jawaban belum tersedia. Coba tanyakan lagi ya.",
      }, 503);
    }
    const usage = payload.usageMetadata &&
        typeof payload.usageMetadata === "object"
      ? payload.usageMetadata as Json
      : {};
    const outputTokens = int(
      usage.candidatesTokenCount,
      estimateTokens(answer),
      0,
      1000000,
    );
    await db!.rpc("record_ai_chat_output_usage", {
      p_user_id: uid,
      p_output_tokens_est: outputTokens,
    });
    return response(request, {
      reply: answer,
      remaining: quota.remaining,
      used: quota.used_count,
      action,
      fast: false,
      sources,
      usage: {
        inputTokens: int(usage.promptTokenCount, inputEstimate, 0, 1000000),
        outputTokens,
      },
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "request_failed";
    const status = message.includes("not_configured")
      ? 503
      : message.includes("unavailable")
      ? 503
      : 400;
    return response(request, { error: message }, status);
  }
});
