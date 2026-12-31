import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";

const FIREBASE_PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";

function json(body: unknown, status = 200): Response {
  return Response.json(body, {
    status,
    headers: { "cache-control": "no-store", "access-control-allow-origin": "*",
      "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
      "access-control-allow-methods": "GET, POST, OPTIONS" },
  });
}

function tripayBaseUrl(): string {
  const mode = (Deno.env.get("TRIPAY_MODE") || "sandbox").trim().toLowerCase();
  if (mode !== "sandbox" && mode !== "production") throw new Error("invalid_tripay_mode");
  return mode === "sandbox" ? "https://tripay.co.id/api-sandbox" : "https://tripay.co.id/api";
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return json({ success: true });
  if (request.method !== "GET" && request.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const auth = await firebaseAuthGate(request, FIREBASE_PROJECT_ID);
  if (auth.response || !auth.claims) return json({ error: "unauthorized" }, 401);

  const apiKey = Deno.env.get("TRIPAY_API_KEY") || "";
  if (!apiKey) return json({ error: "Konfigurasi API Tripay belum lengkap." }, 503);

  try {
    const response = await fetch(`${tripayBaseUrl()}/merchant/payment-channel`, {
      method: "GET",
      headers: { authorization: `Bearer ${apiKey}`, accept: "application/json" },
      signal: AbortSignal.timeout(15000),
    });
    const payload = await response.json().catch(() => null);
    if (!response.ok || payload?.success !== true || !Array.isArray(payload?.data)) {
      console.error("TriPay channel request failed", response.status);
      return json({ error: "Daftar kanal pembayaran belum dapat dimuat." }, 502);
    }
    const channels = payload.data.filter((item: Record<string, unknown>) =>
      item.active === true || item.active === 1 || item.active === "1"
    );
    return json({ success: true, data: channels, mode: Deno.env.get("TRIPAY_MODE") || "sandbox" });
  } catch (error) {
    console.error("TriPay channel request error", error instanceof Error ? error.message : "unknown");
    return json({ error: "Tidak dapat menghubungi layanan pembayaran. Coba lagi." }, 502);
  }
});
