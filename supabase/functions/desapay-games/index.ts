import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { decodeDocument, getDocument } from "../_shared/firestore_rest.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-staging";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";

// PostgreSQL is the only coin-balance authority. No Firestore balance writer exists.
// Default false; if the legacy mirror flag is ever enabled accidentally, fail closed.
const FIRESTORE_COIN_BALANCE_WRITES_ENABLED =
  Deno.env.get("FIRESTORE_COIN_BALANCE_WRITES_ENABLED") === "true";

function assertFirestoreCoinBalanceWritesDisabled(): void {
  if (FIRESTORE_COIN_BALANCE_WRITES_ENABLED) {
    throw new Error("firestore_coin_balance_writes_disabled_postgres_is_authoritative");
  }
}

async function coinRpc(name: string, args: Record<string, unknown>) {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("coin_backend_not_configured");
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}`, "content-type": "application/json" },
    body: JSON.stringify(args),
  });
  const value = await response.json().catch(() => null);
  if (!response.ok) {
    const message = String(value?.message || value?.details || `coin_rpc_${response.status}`);
    throw new Error(message.includes("daily_limit_reached") ? "daily_limit_reached" : message);
  }
  return value as Record<string, unknown>;
}

const cors = {
  "access-control-allow-origin": "https://desapay-staging.web.app",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
};
const json = (body: Record<string, unknown>, status = 200) =>
  Response.json(body, { status, headers: cors });

function safeId(value: unknown): string {
  const id = String(value ?? "");
  if (!/^[a-zA-Z0-9_-]{2,80}$/.test(id)) throw new Error("invalid_game_id");
  return id;
}
function safeRequestId(value: unknown): string {
  const id = String(value ?? "");
  if (!/^[a-zA-Z0-9_-]{16,100}$/.test(id)) throw new Error("invalid_request_id");
  return id;
}

const BUILTIN_GAMES: Record<string, Record<string, unknown>> = {
  desamart: { title: "DesaMart / Lapak Sayur Keliling", template: "desamart", enabled: true, dailyLimit: 100 },
  mancing: { title: "Mancing di Empang Desa", template: "mancing", enabled: true, dailyLimit: 40 },
  lumbung_padi: { title: "Lumbung Padi Desa", template: "lumbung_padi", enabled: true, dailyLimit: 60 },
};

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (request.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);

  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ?? json({ ok: false, error: "unauthorized" }, 401);
  const uid = String(auth.claims.user_id || auth.claims.sub || "");
  if (!uid) return json({ ok: false, error: "unauthorized" }, 401);

  try {
    const body = await request.json();
    const action = String(body.action || "");
    if (!["award", "checkin", "redeem", "cancel_redeem", "catalog", "history", "wallet"].includes(action)) {
      return json({ ok: false, error: "unsupported_action" }, 400);
    }

    if (action === "wallet") {
      const snapshot = await coinRpc("coin_wallet_snapshot", { p_user_id: uid });
      const settingsResponse = await fetch(
        `${SUPABASE_URL}/rest/v1/coin_economy_settings?singleton=eq.true&select=coin_to_idr_rate,max_coin_usage_percent`,
        { headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}` } },
      );
      const settingsRows = await settingsResponse.json().catch(() => []);
      const settings = Array.isArray(settingsRows) ? settingsRows[0] || {} : {};
      return json({
        ok: true,
        coinBalance: Number(snapshot.balance || 0),
        activeCoins: Number(snapshot.active_coins || 0),
        nextExpiry: snapshot.next_expiry ?? null,
        coinToIdrRate: Number(settings.coin_to_idr_rate || 10),
        maxCoinUsagePercent: Number(settings.max_coin_usage_percent || 20),
      });
    }

    if (action === "catalog") {
      const response = await fetch(
        `${SUPABASE_URL}/rest/v1/coin_voucher_catalog?is_active=eq.true&select=voucher_id,title,description,coin_cost&order=coin_cost.asc`,
        { headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}` } },
      );
      const rows = await response.json().catch(() => null);
      if (!response.ok || !Array.isArray(rows)) throw new Error("voucher_catalog_unavailable");
      return json({ ok: true, vouchers: rows });
    }

    if (action === "history") {
      const url = new URL(`${SUPABASE_URL}/rest/v1/coin_voucher_redemptions`);
      url.searchParams.set("user_id", `eq.${uid}`);
      url.searchParams.set("select", "redemption_id,voucher_title,coin_cost,status,voucher_code,created_at,admin_reason");
      url.searchParams.set("order", "created_at.desc");
      url.searchParams.set("limit", "20");
      const response = await fetch(url, { headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}` } });
      const rows = await response.json().catch(() => null);
      if (!response.ok || !Array.isArray(rows)) throw new Error("voucher_history_unavailable");
      return json({ ok: true, redemptions: rows });
    }

    if (action === "redeem") {
      const voucherId = safeId(body.voucherId);
      const requestId = safeRequestId(body.requestId);
      const result = await coinRpc("coin_request_voucher", {
        p_user_id: uid, p_voucher_id: voucherId, p_request_id: requestId,
      });
      return json({ ok: true, ...result });
    }

    if (action === "cancel_redeem") {
      const redemptionId = String(body.redemptionId || "");
      if (!/^[0-9a-f-]{36}$/i.test(redemptionId)) throw new Error("invalid_redemption_id");
      const requestId = safeRequestId(body.requestId);
      const result = await coinRpc("coin_cancel_voucher_redemption", {
        p_user_id: uid, p_redemption_id: redemptionId, p_idempotency_key: requestId,
      });
      return json({ ok: true, ...result });
    }

    const isCheckin = action === "checkin";
    const gameId = isCheckin ? "daily_checkin" : safeId(body.gameId);
    // Accept the new explicit key while retaining requestId compatibility for older APKs.
    const idempotencyKey = safeRequestId(body.idempotency_key || body.requestId);
    let game: Record<string, unknown> = isCheckin ? {} : (BUILTIN_GAMES[gameId] || {});
    if (!isCheckin) {
      const remote = await getDocument(`desapay_games/${gameId}`);
      if (remote) game = { ...game, ...decodeDocument(remote) };
      if (game.enabled !== true) throw new Error("game_unavailable");
    }

    const dailyLimit = isCheckin ? 1 : Math.max(1, Math.min(500, Math.floor(Number(game.dailyLimit || 50))));
    let multiplier = 1;
    let fish: string | null = null;
    if (!isCheckin && game.template === "mancing") {
      const roll = Math.random() * 100;
      const caught = roll < 2
        ? { name: "Ikan Mas Legendaris", multiplier: 10 }
        : roll < 15 ? { name: "Gurame", multiplier: 2 }
        : roll < 45 ? { name: "Nila", multiplier: 1.5 }
        : { name: "Lele", multiplier: 1 };
      fish = caught.name;
      multiplier = caught.multiplier;
    }

    // Deliberately reject any attempt to enable a legacy Firestore coin mirror.
    assertFirestoreCoinBalanceWritesDisabled();
    const result = await coinRpc("coin_game_award_idempotent", {
      p_user_id: uid,
      p_game_id: gameId,
      p_source: isCheckin ? "CHECKIN" : "GAME",
      p_idempotency_key: idempotencyKey,
      p_daily_limit: dailyLimit,
      p_multiplier: multiplier,
      p_fish: fish,
    });

    return json({
      ok: true,
      awarded: Number(result.awarded || 0),
      coinBalance: Number(result.balance || 0),
      todayEarnedCoins: Number(result.today_earned || 0),
      dailyCoinCap: Number(result.daily_cap || 0),
      capReached: result.cap_reached === true || Number(result.today_earned || 0) >= Number(result.daily_cap || 0),
      dailyUsed: Number(result.daily_used || 0),
      dailyLimit: Number(result.daily_limit || dailyLimit),
      fish: result.fish ?? null,
      coinToIdrRate: Number(result.coin_to_idr_rate || 10),
      maxCoinUsagePercent: Number(result.max_coin_usage_percent || 20),
      coinExpiryDays: Number(result.coin_expiry_days || 30),
      reused: result.reused === true,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "game_operation_failed";
    const status = message === "unauthorized" ? 401
      : message === "daily_limit_reached" ? 429
      : message === "game_unavailable" ? 409
      : message === "coin_backend_not_configured"
        || message === "firestore_coin_balance_writes_disabled_postgres_is_authoritative" ? 503
      : 400;
    return json({ ok: false, error: message }, status);
  }
});
