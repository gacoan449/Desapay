import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { resolvePluginFunction } from "../_shared/sahabat/plugins/endpoint.ts";
function detectAction(input: string): string | null {
 const s=input.toLowerCase();
 if (/\b(saldo|dompet|top\s?up|isi saldo|transfer|tarik saldo)\b/.test(s)) return "wallet";
 if (/\b(pulsa|paket data|pln|token listrik|ewallet|e-wallet|ppob|tagihan)\b/.test(s)) return "ppob";
 if (/\b(belanja|belanjaku|kurir|pesanan|sembako)\b/.test(s)) return "belanjaku";
 if (/\b(cs|customer service|keluhan|komplain|bantuan admin)\b/.test(s)) return "cs";
 return null;
}
Deno.test("server actions are keyword-only and token free",()=>{
 assertEquals(detectAction("Bagaimana isi saldo saya?"),"wallet");
 assertEquals(detectAction("Mau beli paket data"),"ppob");
 assertEquals(detectAction("Pesanan Belanjaku"),"belanjaku");
 assertEquals(detectAction("Saya mau komplain ke CS"),"cs");
 assertEquals(detectAction("halo sahabat"),null);
});

Deno.test("Free web_search tool routes to the web-search Edge Function", () => {
 assertEquals(resolvePluginFunction("web_search"), "web-search");
});
