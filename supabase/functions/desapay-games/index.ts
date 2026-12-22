import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import {
  beginTransaction, commitTransaction, createWrite, decodeDocument, getDocument,
  updateWrite,
} from "../_shared/firestore_rest.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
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
    if (action !== "award" && action !== "checkin" && action !== "redeem") {
      return json({ ok: false, error: "unsupported_action" }, 400);
    }

    const gameId = action === "checkin" ? "daily_checkin" : action === "redeem" ? "coin_redemption" : safeId(body.gameId);
    const today = dayKey();
    const dailyId = `${uid}_${today}_${gameId}`;
    const playerId = `${gameId}_${uid}`;
    const transaction = await beginTransaction();
    try {
      const [userDoc, dailyDoc, playerDoc, gameDoc, redemptionDoc] = await Promise.all([
        getDocument(`users/${uid}`, transaction),
        getDocument(`game_daily/${dailyId}`, transaction),
        getDocument(`game_players/${playerId}`, transaction),
        action === "award" ? getDocument(`desapay_games/${gameId}`, transaction) : Promise.resolve(null),
        action === "redeem" ? getDocument("game_settings/coin_redemption", transaction) : Promise.resolve(null),
      ]);
      if (!userDoc?.updateTime) throw new Error("profile_not_found");
      const user = decodeDocument(userDoc);
      const daily = dailyDoc ? decodeDocument(dailyDoc) : {};
      const player = playerDoc ? decodeDocument(playerDoc) : {};
      const presets: Record<string, Record<string, unknown>> = {
        desamart: { title: "DesaMart / Lapak Sayur Keliling", template: "desamart", enabled: true, rewardPerTap: 5, dailyLimit: 100 },
        mancing: { title: "Mancing di Empang Desa", template: "mancing", enabled: true, rewardPerTap: 5, dailyLimit: 40 },
        lumbung_padi: { title: "Lumbung Padi Desa", template: "lumbung_padi", enabled: true, rewardPerTap: 5, dailyLimit: 60 },
      };
      const game = gameDoc ? decodeDocument(gameDoc) : (presets[gameId] || {});
      const redemption = redemptionDoc ? decodeDocument(redemptionDoc) : {};
      if (action === "award" && game.enabled !== true) throw new Error("game_unavailable");
      const limit = action === "checkin" ? 1 : Math.max(1, Math.min(500, Number(game.dailyLimit || 50)));
      const used = Number(daily.playCount || 0);
      if (action !== "redeem" && used >= limit) throw new Error("daily_limit_reached");
      let fish: string | null = null;
      let reward = action === "checkin"
        ? 10
        : action === "redeem" ? -Math.max(1, Math.floor(Number(redemption.coinCost || 0)))
        : Math.max(1, Math.min(1000, Math.floor(Number(game.rewardPerTap || 5))));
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
      const previousBalance = Math.max(0, Number(user.coin_balance || 0));
      if (action === "redeem" && previousBalance < Math.abs(reward)) throw new Error("insufficient_coins");
      const balance = previousBalance + reward;
      const now = new Date().toISOString();
      const writes: Record<string, unknown>[] = [
        updateWrite("users", uid, { coin_balance: balance, coin_updated_at: now }, userDoc.updateTime),
        createWrite("coin_transactions", crypto.randomUUID(), {
          uid, type: action === "checkin" ? "daily_checkin" : action === "redeem" ? "redemption" : "game_reward",
          gameId, amount: reward, balanceAfter: balance, createdAt: now,
          idempotencyKey: dailyId + "_" + String(used + 1),
        }),
      ];
      if (action === "redeem") {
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
          writes.push(gameDoc?.updateTime
            ? updateWrite("desapay_games", gameId, {
              totalCoinsAwarded: Number(game.totalCoinsAwarded || 0) + reward,
            }, gameDoc.updateTime)
            : createWrite("desapay_games", gameId, {
              ...game, totalPlayers: 1, totalCoinsAwarded: reward, createdAt: now, updatedAt: now,
            }));
        } else {
          writes.push(createWrite("game_players", playerId, { uid, gameId, firstPlayedAt: now, lastPlayedAt: now }));
          writes.push(gameDoc?.updateTime
            ? updateWrite("desapay_games", gameId, {
              totalPlayers: Number(game.totalPlayers || 0) + 1,
              totalCoinsAwarded: Number(game.totalCoinsAwarded || 0) + reward,
            }, gameDoc.updateTime)
            : createWrite("desapay_games", gameId, {
              ...game, totalPlayers: 1, totalCoinsAwarded: reward, createdAt: now, updatedAt: now,
            }));
        }
      }
      await commitTransaction(transaction, writes);
      return json({
        ok: true,
        awarded: action === "redeem" ? 0 : reward,
        fish,
        spent: action === "redeem" ? Math.abs(reward) : 0,
        rewardTitle: action === "redeem" ? String(redemption.rewardTitle || "Voucher Belanjaku") : "",
        coinBalance: balance,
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
