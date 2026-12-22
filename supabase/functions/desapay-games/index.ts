import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import {
  beginTransaction, commitTransaction, createWrite, decodeDocument, getDocument,
  queryDocuments, documentId, updateWrite,
} from "../_shared/firestore_rest.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const LEGACY_FIRESTORE_COIN_WRITES_ENABLED = Deno.env.get("LEGACY_FIRESTORE_COIN_WRITES_ENABLED") === "true";
async function coinRpc(name: string, args: Record<string, unknown>) {
  if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("coin_backend_not_configured");
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, { method: "POST",
    headers: { apikey: SERVICE_KEY, authorization: `Bearer ${SERVICE_KEY}`, "content-type": "application/json" },
    body: JSON.stringify(args) });
  const value = await response.json().catch(() => null);
  if (!response.ok) throw new Error(String(value?.message || value?.details || `coin_rpc_${response.status}`));
  return value as Record<string, unknown>;
}
const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
};
const json = (body: Record<string, unknown>, status = 200) =>
  Response.json(body, { status, headers: cors });

function dayKey(date = new Date()): string {
  // Indonesia business day (UTC+7), so daily reset follows local midnight.
  return new Date(date.getTime() + 7 * 60 * 60 * 1000).toISOString().slice(0, 10).replaceAll("-", "");
}
function safeId(value: unknown): string {
  const id = String(value ?? "");
  if (!/^[a-zA-Z0-9_-]{2,80}$/.test(id)) throw new Error("invalid_game_id");
  return id;
}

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
    if (action !== "award" && action !== "checkin" && action !== "redeem" && action !== "wallet") {
      return json({ ok: false, error: "unsupported_action" }, 400);
    }
    if (action === "redeem" && !LEGACY_FIRESTORE_COIN_WRITES_ENABLED) {
      return json({ ok: false, error: "coin_redemption_temporarily_unavailable" }, 409);
    }

    const gameId = action === "checkin" ? "daily_checkin" : action === "redeem" ? "coin_redemption" : action === "wallet" ? "coin_wallet" : safeId(body.gameId);
    const today = dayKey();
    const dailyId = `${uid}_${today}_${gameId}`;
    const playerId = `${gameId}_${uid}`;
    const transaction = await beginTransaction();
    try {
      const [userDoc, dailyDoc, playerDoc, gameDoc, redemptionDoc, economyDoc, earnedDoc, lotDocs] = await Promise.all([
        getDocument(`users/${uid}`, transaction),
        getDocument(`game_daily/${dailyId}`, transaction),
        getDocument(`game_players/${playerId}`, transaction),
        action === "award" ? getDocument(`desapay_games/${gameId}`, transaction) : Promise.resolve(null),
        action === "redeem" ? getDocument("game_settings/coin_redemption", transaction) : Promise.resolve(null),
        getDocument("game_settings/coin_economy", transaction),
        getDocument(`coin_daily_earned/${uid}_${today}`, transaction),
        queryDocuments("coin_lots", [{ field: "uid", value: uid }], 500, transaction),
      ]);
      if (!userDoc?.updateTime) throw new Error("profile_not_found");
      const user = decodeDocument(userDoc);
      const daily = dailyDoc ? decodeDocument(dailyDoc) : {};
      const presets: Record<string, Record<string, unknown>> = {
        desamart: { title: "DesaMart / Lapak Sayur Keliling", template: "desamart", enabled: true, rewardPerTap: 5, dailyLimit: 100 },
        mancing: { title: "Mancing di Empang Desa", template: "mancing", enabled: true, rewardPerTap: 5, dailyLimit: 40 },
        lumbung_padi: { title: "Lumbung Padi Desa", template: "lumbung_padi", enabled: true, rewardPerTap: 5, dailyLimit: 60 },
      };
      const game = gameDoc ? decodeDocument(gameDoc) : (presets[gameId] || {});
      const redemption = redemptionDoc ? decodeDocument(redemptionDoc) : {};
      const economy = economyDoc ? decodeDocument(economyDoc) : {};
      const dailyCap = Math.max(1, Math.min(100000, Number(economy.daily_coin_cap ?? 20)));
      const randomMin = Math.max(1, Math.min(1000, Number(economy.random_coin_min ?? 2)));
      const randomMax = Math.max(randomMin, Math.min(1000, Number(economy.random_coin_max ?? 5)));
      const expiryDays = Math.max(1, Math.min(3650, Number(economy.coin_expiry_days ?? 30)));
      const todayEarned = earnedDoc ? Number(decodeDocument(earnedDoc).today_earned_coins || 0) : 0;
      if (action !== "redeem" && action !== "wallet" && todayEarned >= dailyCap) {
        await commitTransaction(transaction, []);
        const snapshot = await coinRpc("coin_wallet_snapshot", { p_user_id: uid });
        return json({ ok: true, awarded: 0, coinBalance: Number(snapshot.balance || 0), todayEarnedCoins: todayEarned, dailyCoinCap: dailyCap, capReached: true });
      }
      if (action === "award" && game.enabled !== true) throw new Error("game_unavailable");
      if (action === "wallet") {
        const snapshot = await coinRpc("coin_wallet_snapshot", { p_user_id: uid });
        await commitTransaction(transaction, []);
        return json({ ok: true, coinBalance: Number(snapshot.balance || 0),
          activeCoins: Number(snapshot.active_coins || 0), nextExpiry: snapshot.next_expiry ?? null });
      }
      const limit = action === "checkin" ? 1 : Math.max(1, Math.min(500, Number(game.dailyLimit || 50)));
      const used = Number(daily.playCount || 0);
      if (action !== "redeem" && used >= limit) throw new Error("daily_limit_reached");
      let fish: string | null = null;
      let reward = action === "redeem" ? -Math.max(1, Math.floor(Number(redemption.coinCost || 0)))
        : Math.floor(randomMin + Math.random() * (randomMax - randomMin + 1));
      if (action === "award" && game.template === "mancing") {
        const roll = Math.random() * 100;
        const caught = roll < 2
          ? { name: "Ikan Mas Legendaris", multiplier: 10 }
          : roll < 15 ? { name: "Gurame", multiplier: 2 }
          : roll < 45 ? { name: "Nila", multiplier: 1.5 }
          : { name: "Lele", multiplier: 1 };
        fish = caught.name;
        reward = Math.min(5000, Math.round(reward * caught.multiplier));
      }
      if (action === "redeem" && (redemption.enabled !== true || reward >= 0)) throw new Error("redemption_unavailable");
      const nowDate = new Date();
      const now = nowDate.toISOString();
      const nowMs = nowDate.getTime();
      const lots = lotDocs.map((doc) => ({ id: documentId(doc), doc, data: decodeDocument(doc) }));
      const expiredLots = lots.filter((lot) => Number(lot.data.remaining || 0) > 0 && Date.parse(String(lot.data.expires_at || "")) <= nowMs);
      const expiredCoins = expiredLots.reduce((sum, lot) => sum + Number(lot.data.remaining || 0), 0);
      const previousBalance = Math.max(0, Number(user.coin_balance || 0));
      const activeBalance = Math.max(0, previousBalance - expiredCoins);
      const activeLotBalance = lots.filter((lot) => Number(lot.data.remaining || 0) > 0 && Date.parse(String(lot.data.expires_at || "")) > nowMs)
        .reduce((sum, lot) => sum + Number(lot.data.remaining || 0), 0);
      if (action === "redeem" && (activeBalance < Math.abs(reward) || activeLotBalance < Math.abs(reward))) throw new Error("insufficient_active_coins");
      let cappedReward = action === "redeem" ? reward : Math.max(0, Math.min(reward, dailyCap - todayEarned));
      let postgresBalance: number | null = null;
      if (action !== "redeem") {
        const source = action === "checkin" ? "CHECKIN" : "GAME";
        const stableRef = `coin-${uid.slice(0, 64)}-${today}-${gameId.slice(0, 40)}-${used + 1}`;
        const requested = Math.max(randomMin, Math.min(randomMax, cappedReward));
        const awarded = await coinRpc("coin_award", { p_user_id: uid, p_source: source,
          p_source_ref: stableRef, p_idempotency_key: stableRef, p_requested_amount: requested });
        cappedReward = Number(awarded.awarded || 0);
        postgresBalance = Number(awarded.balance || 0);
      }
      const balance = postgresBalance ?? (activeBalance + cappedReward);
      const writes: Record<string, unknown>[] = [];
      if (LEGACY_FIRESTORE_COIN_WRITES_ENABLED) {
        writes.push(updateWrite("users", uid, { coin_balance: balance, coin_updated_at: now }, userDoc.updateTime));
        writes.push(createWrite("coin_transactions", crypto.randomUUID(), {
          uid, type: action === "checkin" ? "daily_checkin" : action === "redeem" ? "redemption" : "game_reward",
          gameId, amount: cappedReward, balanceAfter: balance, createdAt: now,
          idempotencyKey: dailyId + "_" + String(used + 1),
        }));
      }
      if (LEGACY_FIRESTORE_COIN_WRITES_ENABLED) {
        for (const lot of expiredLots) {
          writes.push(updateWrite("coin_lots", lot.id, { remaining: 0, expiredAt: now, status: "EXPIRED" }, lot.doc.updateTime!));
        }
      }
      if (expiredCoins > 0 && LEGACY_FIRESTORE_COIN_WRITES_ENABLED) {
        writes.push(createWrite("coin_transactions", crypto.randomUUID(), {
          uid, type: "expired", amount: -expiredCoins, balanceAfter: balance,
          createdAt: now, idempotencyKey: "expiry_" + today,
        }));
      }
      if (action !== "redeem" && cappedReward > 0 && LEGACY_FIRESTORE_COIN_WRITES_ENABLED) {
        const expiresAt = new Date(nowMs + expiryDays * 86400000).toISOString();
        writes.push(createWrite("coin_lots", crypto.randomUUID(), {
          uid, originalAmount: cappedReward, remaining: cappedReward,
          earned_at: now, expires_at: expiresAt, status: "ACTIVE",
          source: action === "checkin" ? "daily_checkin" : "game_reward",
        }));
        const earnedAfter = todayEarned + cappedReward;
        if (earnedDoc?.updateTime) {
          writes.push(updateWrite("coin_daily_earned", uid + "_" + today, { uid, day: today, today_earned_coins: earnedAfter, updatedAt: now }, earnedDoc.updateTime));
        } else {
          writes.push(createWrite("coin_daily_earned", uid + "_" + today, { uid, day: today, today_earned_coins: earnedAfter, updatedAt: now }));
        }
      }
      if (action === "redeem" && LEGACY_FIRESTORE_COIN_WRITES_ENABLED) {
        let toSpend = Math.abs(reward);
        const activeLots = lots.filter((lot) => Number(lot.data.remaining || 0) > 0 && Date.parse(String(lot.data.expires_at || "")) > nowMs)
          .sort((a,b) => Date.parse(String(a.data.expires_at)) - Date.parse(String(b.data.expires_at)));
        for (const lot of activeLots) {
          if (toSpend <= 0) break;
          const remaining = Number(lot.data.remaining || 0);
          const usedFromLot = Math.min(remaining, toSpend);
          writes.push(updateWrite("coin_lots", lot.id, { remaining: remaining - usedFromLot, status: remaining === usedFromLot ? "CONSUMED" : "ACTIVE" }, lot.doc.updateTime!));
          toSpend -= usedFromLot;
        }
        writes.push(createWrite("coin_redemptions", crypto.randomUUID(), {
          uid, coinCost: Math.abs(reward), rewardType: redemption.rewardType || "belanjaku_voucher",
          rewardTitle: redemption.rewardTitle || "Voucher Belanjaku", rewardValue: Number(redemption.rewardValue || 0),
          status: "PENDING", createdAt: now,
        }));
      }
      if (action !== "redeem") {
        if (dailyDoc?.updateTime) {
          writes.push(updateWrite("game_daily", dailyId, { uid, gameId, day: today, playCount: used + 1, updatedAt: now }, dailyDoc.updateTime));
        } else {
          writes.push(createWrite("game_daily", dailyId, { uid, gameId, day: today, playCount: 1, updatedAt: now }));
        }
      }
      if (action === "award") {
        if (playerDoc?.updateTime) {
          writes.push(updateWrite("game_players", playerId, { uid, gameId, lastPlayedAt: now }, playerDoc.updateTime));
        } else {
          writes.push(createWrite("game_players", playerId, { uid, gameId, firstPlayedAt: now, lastPlayedAt: now }));
        }
        const gameStats = {
          totalPlayers: Number(game.totalPlayers || 0) + (playerDoc?.updateTime ? 0 : 1),
          totalCoinsAwarded: Number(game.totalCoinsAwarded || 0) + cappedReward,
          updatedAt: now,
        };
        writes.push(gameDoc?.updateTime
          ? updateWrite("desapay_games", gameId, gameStats, gameDoc.updateTime)
          : createWrite("desapay_games", gameId, { ...game, ...gameStats, createdAt: now }));
      }
      await commitTransaction(transaction, writes);
      return json({
        ok: true,
        awarded: action === "redeem" ? 0 : cappedReward,
        dailyCoinCap: dailyCap,
        todayEarnedCoins: action === "redeem" ? todayEarned : todayEarned + cappedReward,
        capReached: action !== "redeem" && todayEarned + cappedReward >= dailyCap,
        fish,
        spent: action === "redeem" ? Math.abs(reward) : 0,
        rewardTitle: action === "redeem" ? String(redemption.rewardTitle || "Voucher Belanjaku") : "",
        coinBalance: balance,
        coinToIdrRate: Number(economy.coin_to_idr_rate ?? 10),
        maxCoinUsagePercent: Number(economy.max_coin_usage_percent ?? 20),
        coinExpiryDays: expiryDays,
        dailyUsed: used + (action === "redeem" ? 0 : 1),
        dailyLimit: limit,
      });
    } catch (error) {
      await import("../_shared/firestore_rest.ts").then((m) => m.rollbackTransaction(transaction)).catch(() => {});
      throw error;
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : "game_operation_failed";
    const status = message === "unauthorized" ? 401 : message === "profile_not_found" ? 404 : 400;
    return json({ ok: false, error: message }, status);
  }
});
