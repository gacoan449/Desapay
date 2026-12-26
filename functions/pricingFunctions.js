"use strict";

const crypto = require("node:crypto");
const admin = require("firebase-admin");
const {defineSecret} = require("firebase-functions/params");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");

const db = admin.firestore();
const REGION = "asia-southeast2";
const DIGIFLAZZ_USERNAME = defineSecret("DIGIFLAZZ_USERNAME");
const DIGIFLAZZ_API_KEY = defineSecret("DIGIFLAZZ_API_KEY");
const MAX_BULK_SKUS = 150;
const MAX_PAGE_SIZE = 50;
const PRICING_RULE_CACHE_TTL_MS = 45 * 1000;
const pricingRuleCache = new Map();

function invalidatePricingRuleCache() {
  pricingRuleCache.clear();
}

function safeInteger(value) {
  if (value === null || value === undefined || (typeof value === "string" && !value.trim()) || typeof value === "boolean") return null;
  const n = Number(value);
  return Number.isSafeInteger(n) ? n : null;
}

function cleanText(value, max = 160) {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

function hashKey(value, caseSensitive = false) {
  const normalized = caseSensitive ? String(value) : String(value).toLowerCase();
  return crypto.createHash("sha256").update(normalized).digest("hex");
}

function ruleDocId(scope, key = "") {
  return scope === "global" ? "global" : `${scope}_${hashKey(key, scope === "sku")}`;
}

function normalizeRule(input) {
  const mode = input && input.mode;
  const value = safeInteger(input && input.value);
  const rounding = safeInteger(input && input.rounding) ?? 0;
  if (!["fixed", "percent"].includes(mode) || value === null || value < 0 ||
      (mode === "percent" && value > 10000) || (mode === "fixed" && value > 1000000000) ||
      ![0, 100, 500].includes(rounding)) {
    throw new HttpsError("invalid-argument", "Aturan margin tidak valid.");
  }
  const memberMargins = {};
  const rawMembers = input.memberMargins && typeof input.memberMargins === "object"
    ? input.memberMargins : {};
  for (const level of ["Silver", "Gold", "Platinum", "Diamond"]) {
    const entry = rawMembers[level];
    if (entry == null) continue;
    const memberMode = entry.mode;
    const memberValue = safeInteger(entry.value);
    if (!["fixed", "percent"].includes(memberMode) || memberValue === null ||
        memberValue < 0 || (memberMode === "percent" && memberValue > 10000) ||
        (memberMode === "fixed" && memberValue > 1000000000)) {
      throw new HttpsError("invalid-argument", `Margin member ${level} tidak valid.`);
    }
    memberMargins[level] = {mode: memberMode, value: memberValue};
  }
  const startsAtMs = input.startsAtMs == null ? 0 : safeInteger(input.startsAtMs);
  if (startsAtMs === null || startsAtMs < 0) {
    throw new HttpsError("invalid-argument", "Tanggal berlaku tidak valid.");
  }
  return {mode, value, rounding, memberMargins, startsAtMs};
}

async function requireFinance(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Admin harus login.");
  const token = request.auth.token || {};
  const role = validateFinanceToken(token);
  if (!role) throw new HttpsError("permission-denied", "Akses hanya untuk Finance atau Super Admin dengan sesi TOTP untuk Super Admin.");
  try {
    const user = await admin.auth().getUser(request.auth.uid);
    if (!user.customClaims || user.customClaims.adminRole !== role) {
      throw new Error("CLAIM_MISMATCH");
    }
  } catch (_) {
    throw new HttpsError("permission-denied", "Custom claim admin tidak valid.");
  }
  return {uid: request.auth.uid, role};
}

function auditWrite(actor, action, resourcePath, before, after, extra = {}) {
  return db.collection("audit_logs").add({
    action,
    actorUid: actor.uid,
    actorRole: actor.role,
    resourcePath,
    before: before == null ? null : before,
    after: after == null ? null : after,
    ...extra,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
}

async function fetchDigiflazzPriceList() {
  const username = DIGIFLAZZ_USERNAME.value();
  const apiKey = DIGIFLAZZ_API_KEY.value();
  if (!username || !apiKey) throw new Error("Credential Digiflazz belum dikonfigurasi.");
  const sign = crypto.createHash("md5")
      .update(username + apiKey + "pricelist", "utf8").digest("hex");
  const response = await fetch("https://api.digiflazz.com/v1/price-list", {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify({cmd: "prepaid", username, sign}),
  });
  const body = await response.text();
  let parsed;
  try {
    parsed = JSON.parse(body);
  } catch (_) {
    throw new Error("Respons price-list Digiflazz bukan JSON.");
  }
  if (!response.ok) throw new Error(`Digiflazz HTTP ${response.status}`);
  const rows = Array.isArray(parsed.data) ? parsed.data :
    (Array.isArray(parsed.data && parsed.data.data) ? parsed.data.data : null);
  if (!rows) throw new Error("Struktur price-list Digiflazz tidak dikenal.");
  return rows;
}

function mapProviderProduct(row) {
  if (!row || typeof row !== "object") return null;
  const sku = cleanText(row.buyer_sku_code, 120);
  const cost = safeInteger(row.price);
  if (!sku || sku.includes("/") || cost === null || cost < 0) return null;
  return {
    sku,
    product_name: cleanText(row.product_name, 200),
    category: cleanText(row.category, 80),
    brand: cleanText(row.brand, 100),
    type: cleanText(row.type, 60),
    seller_product_status: row.seller_product_status === true,
    buyer_product_status: row.buyer_product_status === true,
    providerAvailable: row.seller_product_status === true && row.buyer_product_status === true,
    desc: cleanText(row.desc, 500),
    price: cost,
    cost,
  };
}

async function computeMemberPriceMap(product, sku, override = null, resolvedOverride = undefined) {
  const cost = safeInteger(product.cost ?? product.price);
  if (cost === null || cost < 0) return null;
  const resolved = resolvedOverride === undefined
    ? await resolveRule(product, sku, override)
    : resolvedOverride;
  const levels = ["Silver", "Gold", "Platinum", "Diamond"];
  const prices = {};
  if (resolved) {
    for (const level of levels) {
      const price = calculatePrice(cost, resolved.rule, level);
      if (price === null) return null;
      prices[level] = price;
    }
    return prices;
  }
  const legacyPrice = safeInteger(product.legacySellingPrice ?? product.sellingPrice ?? product.selling_price ??
    product.hargaJual ?? product.harga_jual);
  const legacyMargin = safeInteger(product.margin) ?? 0;
  const price = legacyPrice !== null && legacyPrice > 0 ? legacyPrice : cost + legacyMargin;
  if (!Number.isSafeInteger(price) || price <= 0) return null;
  for (const level of levels) prices[level] = price;
  return prices;
}

async function tryAcquireSyncLock(runTransaction, syncStateRef, lockOwner, now = Date.now()) {
  return runTransaction(async (tx) => {
    const snap = await tx.get(syncStateRef);
    const state = snap.exists ? snap.data() || {} : {};
    const lockUntil = safeInteger(state.lockUntil) ?? 0;
    if (lockUntil > now) return false;
    tx.set(syncStateRef, {
      lockOwner,
      lockUntil: now + 3 * 60 * 1000,
      lockStartedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, {merge: true});
    return true;
  });
}

async function syncProducts(source = "manual") {
  const rows = await fetchDigiflazzPriceList();
  const mapped = rows.map(mapProviderProduct).filter(Boolean);
  if (mapped.length === 0) throw new Error("Price-list kosong atau tidak valid; data lama dipertahankan.");
  const syncedAt = admin.firestore.FieldValue.serverTimestamp();
  let created = 0;
  let updated = 0;
  for (let offset = 0; offset < mapped.length; offset += 200) {
    const chunk = mapped.slice(offset, offset + 200);
    const refs = chunk.map((item) => db.collection("products").doc(item.sku));
    const snapshots = await db.getAll(...refs);
    const prepared = await Promise.all(chunk.map(async (item, index) => {
      const snap = snapshots[index];
      const old = snap.exists ? snap.data() || {} : {};
      const oldCost = safeInteger(old.cost ?? old.price);
      const oldSellingPrice = safeInteger(old.sellingPrice ?? old.selling_price);
      const oldMemberPrices = old.memberPrices || null;
      const preservedMargin = safeInteger(old.margin) ??
        (oldSellingPrice !== null && oldCost !== null ? oldSellingPrice - oldCost : 0);
      const baselinePrice = item.cost + preservedMargin;
      const next = {
        ...item,
        name: item.product_name,
        active: snap.exists ? old.active !== false : item.providerAvailable,
        isTest: old.isTest === true,
        // Provider sync refreshes modal but preserves the configured margin amount/rules.
        margin: preservedMargin,
        sellingPrice: baselinePrice,
        selling_price: baselinePrice,
        priceLabel: old.priceLabel || "",
        displayOrder: safeInteger(old.displayOrder) ?? 0,
        promoPrice: safeInteger(old.promoPrice),
        lastPriceSyncAt: syncedAt,
        priceSyncSource: source,
        updatedAt: syncedAt,
      };
      const activeRule = await resolveRule(next, item.sku);
      next.legacySellingPrice = activeRule
        ? (safeInteger(old.legacySellingPrice) ?? (oldSellingPrice ?? baselinePrice))
        : baselinePrice;
      const memberPrices = await computeMemberPriceMap(next, item.sku, null, activeRule);
      if (memberPrices) {
        next.memberPrices = memberPrices;
        next.sellingPrice = memberPrices.Silver;
        next.selling_price = memberPrices.Silver;
        next.margin = memberPrices.Silver - item.cost;
      }
      for (const key of Object.keys(next)) {
        if (next[key] === undefined) delete next[key];
      }
      return {item, snap, old, oldCost, oldSellingPrice, oldMemberPrices, next};
    }));
    const batch = db.batch();
    for (const entry of prepared) {
      const {item, snap, old, oldCost, oldSellingPrice, oldMemberPrices, next} = entry;
      const ref = db.collection("products").doc(item.sku);
      batch.set(ref, next, {merge: true});
      const oldAvailability = old.providerAvailable === true;
      if (!snap.exists || oldCost !== item.cost || oldAvailability !== item.providerAvailable ||
          oldSellingPrice !== safeInteger(next.sellingPrice)) {
        batch.set(db.collection("price_history").doc(), {
          sku: item.sku,
          action: snap.exists ? "DIGIFLAZZ_SYNC" : "PRODUCT_IMPORTED",
          oldCost,
          newCost: item.cost,
          oldPrice: oldSellingPrice,
          newPrice: safeInteger(next.sellingPrice),
          oldMemberPrices,
          newMemberPrices: next.memberPrices || null,
          oldStatus: oldAvailability ? "available" : "unavailable",
          newStatus: item.providerAvailable ? "available" : "unavailable",
          actorUid: source === "manual" ? "admin" : "system",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      if (snap.exists) updated++; else created++;
    }
    await batch.commit();
  }
  return {received: rows.length, valid: mapped.length, created, updated};
}

exports.adminSyncDigiflazzProducts = onCall({
  region: REGION,
  timeoutSeconds: 120,
  memory: "512MiB",
  secrets: [DIGIFLAZZ_USERNAME, DIGIFLAZZ_API_KEY],
}, async (request) => {
  const actor = await requireFinance(request);
  const syncStateRef = db.collection("settings").doc("pricing_sync");
  const force = request.data && request.data.force === true;
  const lockOwner = crypto.randomUUID();
  const now = Date.now();
  const lockAcquired = await tryAcquireSyncLock(
    (callback) => db.runTransaction(callback),
    syncStateRef,
    lockOwner,
    now,
  );
  if (!lockAcquired) return {success: true, skipped: true, reason: "in_progress"};

  try {
    const syncStateSnap = await syncStateRef.get();
    const lastSyncAtMs = safeInteger(syncStateSnap.data() && syncStateSnap.data().lastSyncAtMs);
    if (!force && lastSyncAtMs !== null && Date.now() - lastSyncAtMs < 24 * 60 * 60 * 1000) {
      return {success: true, skipped: true, lastSyncAtMs};
    }
    const result = await syncProducts(force ? "manual" : "auto_on_finance_open");
    await syncStateRef.set({
      lastSyncAtMs: Date.now(),
      lastSyncAt: admin.firestore.FieldValue.serverTimestamp(),
      lastSyncSource: force ? "manual" : "auto_on_finance_open",
    }, {merge: true});
    await auditWrite(actor, "PRODUCT_PRICE_SYNC", "products", null, result);
    return {success: true, skipped: false, ...result};
  } catch (error) {
    logger.error("Admin Digiflazz product sync failed", error);
    throw new HttpsError("internal", "Sinkronisasi Digiflazz gagal; data lama tidak dihapus.");
  } finally {
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(syncStateRef);
      if (!snap.exists || (snap.data() || {}).lockOwner !== lockOwner) return;
      tx.set(syncStateRef, {
        lockOwner: admin.firestore.FieldValue.delete(),
        lockUntil: 0,
        lockReleasedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, {merge: true});
    });
  }
});

exports.adminListPricingProducts = onCall({region: REGION, timeoutSeconds: 60}, async (request) => {
  await requireFinance(request);
  const data = request.data || {};
  const pageSize = safeInteger(data.pageSize || 25);
  if (pageSize === null || pageSize < 1 || pageSize > MAX_PAGE_SIZE) {
    throw new HttpsError("invalid-argument", "Ukuran halaman produk tidak valid.");
  }
  const filters = {
    category: cleanText(data.category, 80),
    brand: cleanText(data.brand, 100),
    status: cleanText(data.status, 30),
    skuPrefix: cleanText(data.skuPrefix, 120),
  };
  let query = db.collection("products");
  if (filters.category) query = query.where("category", "==", filters.category);
  if (filters.brand) query = query.where("brand", "==", filters.brand);
  if (filters.status === "available") query = query.where("providerAvailable", "==", true);
  if (filters.status === "unavailable") query = query.where("providerAvailable", "==", false);
  query = query.orderBy(admin.firestore.FieldPath.documentId());
  const cursor = cleanText(data.cursor, 1500);
  if (filters.skuPrefix) {
    query = cursor ? query.startAfter(cursor) : query.startAt(filters.skuPrefix);
    query = query.endAt(filters.skuPrefix + "\\uf8ff");
  } else if (cursor) {
    query = query.startAfter(cursor);
  }
  const snapshot = await query.limit(pageSize + 1).get();
  const page = snapshot.docs.slice(0, pageSize);
  const items = await Promise.all(page.map(async (doc) => {
    const p = doc.data() || {};
    const cost = safeInteger(p.cost ?? p.price);
    const memberPrices = await computeMemberPriceMap(p, doc.id);
    const sellingPrice = memberPrices ? memberPrices.Silver : safeInteger(p.sellingPrice ?? p.selling_price);
    return {
      sku: doc.id,
      name: cleanText(p.product_name || p.productName || p.name, 200),
      category: cleanText(p.category, 80),
      brand: cleanText(p.brand, 100),
      cost,
      status: p.providerAvailable === true ? "available" : "unavailable",
      active: p.active !== false,
      label: cleanText(p.priceLabel, 30),
      displayOrder: safeInteger(p.displayOrder) ?? 0,
      promoPrice: safeInteger(p.promoPrice),
      sellingPrice,
      margin: cost !== null && sellingPrice !== null
        ? sellingPrice - cost
        : safeInteger(p.margin) ?? 0,
      memberPrices,
    };
  }));
  return {
    items,
    nextCursor: snapshot.docs.length > pageSize && page.length ? page[page.length - 1].id : null,
  };
});

function effectiveRule(rule, now = Date.now()) {
  if (!rule) return null;
  const startsAtMs = safeInteger(rule.startsAtMs) ?? 0;
  if (startsAtMs > now) return effectiveRule(rule.fallbackRule, now);
  return rule;
}

async function getActiveRule(scope, key) {
  const ref = db.collection("pricing_rules").doc(ruleDocId(scope, key));
  const cacheKey = ref.id;
  const cached = pricingRuleCache.get(cacheKey);
  const now = Date.now();
  if (cached && cached.expiresAt > now) {
    const active = effectiveRule(cached.raw, now);
    return active ? {...active, _id: cacheKey, _ref: ref} : null;
  }
  const snap = await ref.get();
  if (!snap.exists) {
    pricingRuleCache.set(cacheKey, {version: null, raw: null, expiresAt: now + PRICING_RULE_CACHE_TTL_MS});
    return null;
  }
  const raw = snap.data() || {};
  const rule = effectiveRule(raw, now);
  const value = rule ? {...rule, _id: snap.id, _ref: ref} : null;
  pricingRuleCache.set(cacheKey, {
    version: safeInteger(raw.version),
    raw,
    expiresAt: now + PRICING_RULE_CACHE_TTL_MS,
  });
  return value;
}

async function resolveRuleFromLookup(product, sku, lookup, override = null, now = Date.now()) {
  const category = cleanText(product.category, 80);
  const brand = cleanText(product.brand, 100);
  const candidates = [["sku", sku], ["brand", brand], ["category", category], ["global", ""]];
  for (const [scope, key] of candidates) {
    if (scope !== "global" && !key) continue;
    if (override && scope === override.scope &&
        (scope === "global" || key.toLowerCase() === override.key.toLowerCase())) {
      const active = effectiveRule(override.rule, now);
      if (active) return {rule: active, scope, key};
      continue;
    }
    const raw = await lookup(scope, key);
    const active = effectiveRule(raw, now);
    if (active) return {rule: active, scope, key};
  }
  return null;
}

async function resolveRule(product, sku, override = null) {
  return resolveRuleFromLookup(product, sku, (scope, key) => getActiveRule(scope, key), override);
}

function validateFinanceToken(token) {
  const role = token && token.adminRole;
  if (!["finance", "super_admin"].includes(role)) return null;
  if (role === "super_admin" && ((token.firebase || {}).sign_in_second_factor !== "totp")) return null;
  return role;
}

function rollbackVersionMatches(current, history) {
  return Boolean(current && history && current.version === history.nextRuleVersion);
}

function normalizeImportItems(items) {
  if (!Array.isArray(items) || !items.length || items.length > MAX_BULK_SKUS) {
    throw new Error("Impor dibatasi 1–150 produk per operasi.");
  }
  const normalized = items.map((item) => {
    const sku = cleanText(item && item.sku, 120);
    const margin = item && (item.margin == null || item.margin === "") ? null : safeInteger(item && item.margin);
    const label = cleanText(item && item.label, 30);
    const displayOrder = safeInteger(item && item.displayOrder);
    const promoPrice = item && (item.promoPrice == null || item.promoPrice === "") ? null : safeInteger(item && item.promoPrice);
    if (!sku || sku.includes("/") || (margin !== null && (margin < 0 || margin > 1000000000)) ||
        (item && item.margin != null && item.margin !== "" && margin === null) ||
        !["", "Terlaris", "Promo", "Baru"].includes(label) ||
        displayOrder === null || displayOrder < 0 ||
        (promoPrice !== null && (promoPrice <= 0 || promoPrice > 1000000000)) ||
        (item && item.promoPrice != null && item.promoPrice !== "" && promoPrice === null)) {
      throw new Error("Ada baris Excel dengan data tidak valid.");
    }
    return {sku, margin, label, displayOrder, promoPrice};
  });
  if (new Set(normalized.map((item) => item.sku)).size !== normalized.length) {
    throw new Error("SKU duplikat ditemukan dalam file Excel.");
  }
  return normalized;
}

function trustedPriceResult(product, memberLevel, resolvedRule) {
  if (!product || product.providerAvailable === false) return {price: null, reason: "PROVIDER_UNAVAILABLE"};
  const disableLossProducts = Boolean(resolvedRule && resolvedRule.rule.disableLossProducts === true);
  const cost = safeInteger(product.cost ?? product.price);
  if (cost === null || cost < 0) return null;
  const prices = resolvedRule
    ? Object.fromEntries(["Silver", "Gold", "Platinum", "Diamond"].map((level) => [level, calculatePrice(cost, resolvedRule.rule, level)]))
    : null;
  if (resolvedRule && prices && Object.values(prices).some((price) => price === null)) return null;
  const legacyPrice = safeInteger(product.legacySellingPrice ?? product.sellingPrice ?? product.selling_price ??
    product.hargaJual ?? product.harga_jual);
  const legacyMargin = safeInteger(product.margin) ?? 0;
  const selectedPrice = prices
    ? prices[normalizeMemberLevel(memberLevel)]
    : (legacyPrice !== null && legacyPrice > 0 ? legacyPrice : cost + legacyMargin);
  if (!Number.isSafeInteger(selectedPrice) || selectedPrice <= 0 || selectedPrice < cost) {
    return {price: null, reason: "BELOW_COST", data: product, cost, disableLossProducts};
  }
  if (disableLossProducts && prices && Object.values(prices).some((price) => price <= cost)) {
    return {price: null, reason: "BELOW_COST", data: product, cost, disableLossProducts: true};
  }
  return {price: selectedPrice, data: product, cost, margin: selectedPrice - cost};
}

function normalizeMemberLevel(value) {
  const normalized = cleanText(value, 30).toLowerCase();
  if (normalized === "gold") return "Gold";
  if (normalized === "platinum") return "Platinum";
  if (normalized === "diamond") return "Diamond";
  return "Silver";
}

function calculatePrice(cost, rule, memberLevel = "Silver") {
  if (!rule) return null;
  const memberRule = rule.memberMargins && rule.memberMargins[memberLevel];
  const selected = memberRule || rule;
  const margin = selected.mode === "percent"
    ? Number((BigInt(cost) * BigInt(selected.value) + 99n) / 100n)
    : selected.value;
  const rounding = safeInteger(rule.rounding) ?? 0;
  let price = cost + margin;
  if (rounding > 0) price = Math.ceil(price / rounding) * rounding;
  if (!Number.isSafeInteger(price) || price < cost || price > 1000000000) return null;
  return price;
}

async function computeProductPrice(product, sku, memberLevel = "Silver", override = null, resolvedOverride = undefined) {
  const cost = safeInteger(product.cost ?? product.price);
  if (cost === null || cost < 0) return null;
  const resolved = resolvedOverride === undefined
    ? await resolveRule(product, sku, override)
    : resolvedOverride;
  if (resolved) {
    const price = calculatePrice(cost, resolved.rule, memberLevel);
    return price === null ? null : {price, cost, margin: price - cost, rule: resolved};
  }
  const legacyPrice = safeInteger(product.legacySellingPrice ?? product.sellingPrice ?? product.selling_price ??
    product.hargaJual ?? product.harga_jual);
  const margin = safeInteger(product.margin) ?? 0;
  const price = legacyPrice !== null && legacyPrice > 0 ? legacyPrice : cost + margin;
  if (!Number.isSafeInteger(price) || price <= 0) return null;
  return {price, cost, margin: price - cost, rule: null};
}

exports.getCatalogPrices = onCall({region: REGION, timeoutSeconds: 60}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Login diperlukan untuk memuat harga katalog.");
  const rawSkus = Array.isArray(request.data && request.data.skus) ? request.data.skus : [];
  const skus = [...new Set(rawSkus.map((value) => cleanText(value, 120)).filter((value) => value && !value.includes("/")))];
  if (!skus.length || skus.length > MAX_BULK_SKUS) {
    throw new HttpsError("invalid-argument", "Permintaan harga katalog dibatasi 1–150 SKU.");
  }
  const snaps = await db.getAll(...skus.map((sku) => db.collection("products").doc(sku)));
  const items = [];
  for (const snap of snaps) {
    if (!snap.exists) continue;
    const product = snap.data() || {};
    const resolved = await resolveRule(product, snap.id);
    const memberPrices = await computeMemberPriceMap(product, snap.id, null, resolved);
    if (!memberPrices) continue;
    const cost = safeInteger(product.cost ?? product.price);
    const disableLossProducts = Boolean(resolved && resolved.rule.disableLossProducts === true);
    const belowCost = Boolean(cost !== null && Object.values(memberPrices).some((price) =>
      price < cost || (disableLossProducts && price <= cost)));
    items.push({
      sku: snap.id,
      sellingPrice: memberPrices.Silver,
      memberPrices,
      providerAvailable: product.providerAvailable !== false,
      active: product.active !== false && !belowCost,
      priceUnavailableReason: belowCost ? "BELOW_COST" : null,
    });
  }
  return {items};
});

async function refreshProductPricesForScope(scope, key, actorUid = "system") {
  const ruleSnap = await db.collection("pricing_rules").doc(ruleDocId(scope, key)).get();
  const disableLossProducts = ruleSnap.exists && ruleSnap.data().disableLossProducts === true;
  let baseQuery = db.collection("products");
  if (scope === "sku") {
    const snap = await db.collection("products").doc(key).get();
    if (!snap.exists) return 0;
    const product = snap.data() || {};
    const memberPrices = await computeMemberPriceMap(product, snap.id);
    if (!memberPrices) return 0;
    const oldPrice = safeInteger(product.sellingPrice ?? product.selling_price);
    const patch = {
      legacySellingPrice: safeInteger(product.legacySellingPrice) ?? (oldPrice ?? memberPrices.Silver),
      sellingPrice: memberPrices.Silver, selling_price: memberPrices.Silver,
      margin: memberPrices.Silver - (safeInteger(product.cost ?? product.price) ?? 0), memberPrices,
      priceUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (disableLossProducts && Object.values(memberPrices).some((price) => price <= (safeInteger(product.cost ?? product.price) ?? 0))) {
      patch.active = false;
      patch.priceDisabledReason = "BELOW_COST";
      patch.priceDisabledAt = admin.firestore.FieldValue.serverTimestamp();
    }
    await snap.ref.set(patch, {merge: true});
    if (oldPrice !== memberPrices.Silver) {
      await db.collection("price_history").add({
        sku: snap.id, action: "PRICE_REFRESH",
        oldPrice, newPrice: memberPrices.Silver,
        oldMemberPrices: product.memberPrices || null, newMemberPrices: memberPrices,
        actorUid, createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    return 1;
  }
  if (scope === "category") baseQuery = baseQuery.where("category", "==", key);
  if (scope === "brand") baseQuery = baseQuery.where("brand", "==", key);
  baseQuery = baseQuery.orderBy(admin.firestore.FieldPath.documentId());
  let cursor = null;
  let processed = 0;
  while (true) {
    let query = baseQuery.limit(100);
    if (cursor) query = query.startAfter(cursor);
    const page = await query.get();
    if (page.empty) break;
    const batch = db.batch();
    for (const doc of page.docs) {
      const product = doc.data() || {};
      const memberPrices = await computeMemberPriceMap(product, doc.id);
      if (!memberPrices) continue;
      const oldPrice = safeInteger(product.sellingPrice ?? product.selling_price);
      if (oldPrice === memberPrices.Silver &&
          JSON.stringify(product.memberPrices || {}) === JSON.stringify(memberPrices)) continue;
      const productPatch = {
        legacySellingPrice: safeInteger(product.legacySellingPrice) ?? (oldPrice ?? memberPrices.Silver),
        sellingPrice: memberPrices.Silver,
        selling_price: memberPrices.Silver,
        margin: memberPrices.Silver - (safeInteger(product.cost ?? product.price) ?? 0),
        memberPrices,
        priceUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      if (disableLossProducts && Object.values(memberPrices).some((price) => price <= (safeInteger(product.cost ?? product.price) ?? 0))) {
        productPatch.active = false;
        productPatch.priceDisabledReason = "BELOW_COST";
        productPatch.priceDisabledAt = admin.firestore.FieldValue.serverTimestamp();
      }
      batch.set(doc.ref, productPatch, {merge: true});
      batch.set(db.collection("price_history").doc(), {
        sku: doc.id,
        action: "SCHEDULED_PRICE_ACTIVATED",
        oldPrice,
        newPrice: memberPrices.Silver,
        oldMemberPrices: product.memberPrices || null,
        newMemberPrices: memberPrices,
        cost: safeInteger(product.cost ?? product.price),
        actorUid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      processed++;
    }
    await batch.commit();
    cursor = page.docs[page.docs.length - 1].id;
    if (processed > 5000) throw new Error("PRICE_REFRESH_LIMIT_EXCEEDED");
    if (page.size < 100) break;
  }
  return processed;
}


exports.adminPreviewPricing = onCall({region: REGION, timeoutSeconds: 60}, async (request) => {
  await requireFinance(request);
  const data = request.data || {};
  const scope = cleanText(data.scope, 20);
  const key = cleanText(data.key, 120);
  if (!["global", "category", "brand", "sku", "selection"].includes(scope) ||
      (!["global", "selection"].includes(scope) && !key) || key.includes("/")) {
    throw new HttpsError("invalid-argument", "Cakupan aturan harga tidak valid.");
  }
  const rule = normalizeRule(data.rule || {});
  const skus = Array.isArray(data.skus)
    ? [...new Set(data.skus.map((v) => cleanText(v, 120)).filter((v) => v && !v.includes("/")))]
    : [];
  let docs = [];
  let sampleOnly = false;
  if (scope === "selection" && !skus.length) throw new HttpsError("invalid-argument", "Pilih minimal satu SKU.");
  if (skus.length) {
    if (skus.length > MAX_BULK_SKUS) throw new HttpsError("invalid-argument", "Maksimal 150 SKU per pratinjau.");
    const refs = skus.map((sku) => db.collection("products").doc(sku));
    const snaps = await db.getAll(...refs);
    docs = snaps.filter((snap) => snap.exists);
  } else if (scope === "category") {
    const snap = await db.collection("products").where("category", "==", key)
        .orderBy(admin.firestore.FieldPath.documentId()).limit(MAX_BULK_SKUS + 1).get();
    sampleOnly = snap.size > MAX_BULK_SKUS;
    docs = snap.docs.slice(0, MAX_BULK_SKUS);
  } else if (scope === "brand") {
    const snap = await db.collection("products").where("brand", "==", key)
        .orderBy(admin.firestore.FieldPath.documentId()).limit(MAX_BULK_SKUS + 1).get();
    sampleOnly = snap.size > MAX_BULK_SKUS;
    docs = snap.docs.slice(0, MAX_BULK_SKUS);
  } else if (scope === "sku") {
    const snap = await db.collection("products").doc(key).get();
    if (snap.exists) docs = [snap];
  } else {
    const snap = await db.collection("products")
        .orderBy(admin.firestore.FieldPath.documentId()).limit(MAX_BULK_SKUS + 1).get();
    sampleOnly = snap.size > MAX_BULK_SKUS;
    docs = snap.docs.slice(0, MAX_BULK_SKUS);
  }
  const ruleOverride = {scope, key, rule};
  const items = [];
  for (const doc of docs) {
    const product = doc.data() || {};
    if (scope === "sku" && doc.id !== key) continue;
    if (scope === "brand" && cleanText(product.brand, 100).toLowerCase() !== key.toLowerCase()) continue;
    if (scope === "category" && cleanText(product.category, 80).toLowerCase() !== key.toLowerCase()) continue;
    const cost = safeInteger(product.cost ?? product.price);
    const current = await computeProductPrice(product, doc.id);
    const productOverride = scope === "selection" ? {scope: "sku", key: doc.id, rule} : ruleOverride;
    const nextMemberPrices = await computeMemberPriceMap(product, doc.id, productOverride);
    const next = nextMemberPrices ? {
      price: nextMemberPrices.Silver,
      margin: nextMemberPrices.Silver - (cost ?? 0),
    } : null;
    if (!next) {
      items.push({sku: doc.id, name: cleanText(product.product_name, 200), cost, oldPrice: current && current.price, newPrice: null, warning: "Harga baru tidak valid atau tidak aman."});
      continue;
    }
    const minimumMargin = safeInteger(data.minimumMargin) ?? 0;
    const warning = [];
    if (Object.values(nextMemberPrices).some((price) => price <= (cost ?? 0))) warning.push("Ada level member dengan harga tidak melebihi modal.");
    if (next.margin < minimumMargin) warning.push("Margin di bawah batas minimum.");
    if (product.providerAvailable !== true) warning.push("SKU sedang gangguan dari provider.");
    items.push({
      sku: doc.id,
      name: cleanText(product.product_name || product.productName, 200),
      cost,
      oldPrice: current && current.price,
      newPrice: next.price,
      margin: next.margin,
      memberPrices: nextMemberPrices,
      warning: warning.join(" "),
    });
  }
  const previous = scope === "selection" ? null : await db.collection("pricing_rules").doc(ruleDocId(scope, key)).get();
  let affectedCount = items.length;
  if (scope === "global" || scope === "category" || scope === "brand") {
    let countQuery = db.collection("products");
    if (scope === "category") countQuery = countQuery.where("category", "==", key);
    if (scope === "brand") countQuery = countQuery.where("brand", "==", key);
    affectedCount = (await countQuery.count().get()).data().count;
  }
  let statsItems = items;
  if (scope === "global" || ((scope === "category" || scope === "brand") && affectedCount > MAX_BULK_SKUS)) {
    let statsQuery = db.collection("products");
    if (scope === "category") statsQuery = statsQuery.where("category", "==", key);
    if (scope === "brand") statsQuery = statsQuery.where("brand", "==", key);
    const allDocs = (await statsQuery.orderBy(admin.firestore.FieldPath.documentId()).get()).docs;
    if (allDocs.length !== affectedCount) throw new HttpsError("aborted", "Jumlah SKU berubah saat pratinjau. Muat ulang.");
    statsItems = [];
    for (const doc of allDocs) {
      const product = doc.data() || {};
      const oldPrice = await computeProductPrice(product, doc.id);
      const nextPrices = await computeMemberPriceMap(product, doc.id, {scope, key, rule});
      if (!nextPrices) throw new HttpsError("failed-precondition", `Harga hasil aturan untuk SKU ${doc.id} tidak valid.`);
      statsItems.push({oldPrice: oldPrice ? oldPrice.price : null, newPrice: nextPrices.Silver});
    }
  }
  const changedRows = statsItems.filter((item) => Number.isSafeInteger(item.oldPrice) && item.oldPrice > 0 && Number.isSafeInteger(item.newPrice));
  const averageChangePercent = changedRows.length ? changedRows.reduce((sum, item) => sum + Math.abs((item.newPrice - item.oldPrice) / item.oldPrice) * 100, 0) / changedRows.length : 0;
  return {scope, key, count: items.length, affectedCount, averageChangePercent,
    largePriceChange: averageChangePercent > 30, sampleOnly, items,
    previousRule: previous && previous.exists ? previous.data() : null,
    hasWarnings: items.some((item) => !!item.warning) || averageChangePercent > 30};
});

exports.adminApplyPricing = onCall({region: REGION, timeoutSeconds: 120}, async (request) => {
  if ((request.data || {}).confirmed !== true) throw new HttpsError("failed-precondition", "Pratinjau wajib dikonfirmasi sebelum menyimpan.");
  const actor = await requireFinance(request);
  const data = request.data || {};
  const scope = cleanText(data.scope, 20);
  const key = cleanText(data.key, 120);
  if (!["global", "category", "brand", "sku", "selection"].includes(scope) ||
      (!["global", "selection"].includes(scope) && !key) || key.includes("/")) {
    throw new HttpsError("invalid-argument", "Cakupan aturan harga tidak valid.");
  }
  const rule = normalizeRule(data.rule || {});
  const skus = Array.isArray(data.skus)
    ? [...new Set(data.skus.map((v) => cleanText(v, 120)).filter((v) => v && !v.includes("/")))]
    : [];
  if (!skus.length || skus.length > MAX_BULK_SKUS) {
    throw new HttpsError("invalid-argument", "Daftar SKU pratinjau wajib dikirim (maksimal 150).");
  }
  let affectedCount = skus.length;
  if (scope === "global" || scope === "category" || scope === "brand") {
    let countQuery = db.collection("products");
    if (scope === "category") countQuery = countQuery.where("category", "==", key);
    if (scope === "brand") countQuery = countQuery.where("brand", "==", key);
    affectedCount = (await countQuery.count().get()).data().count;
  }
  if ((scope === "global" || affectedCount > MAX_BULK_SKUS) && safeInteger(data.confirmAffectedCount) !== affectedCount) {
    throw new HttpsError("failed-precondition", `Ketik jumlah SKU terdampak yang tepat: ${affectedCount}.`);
  }
  let targetSnaps = [];
  if (scope === "selection") {
    targetSnaps = await db.getAll(...skus.map((sku) => db.collection("products").doc(sku)));
    targetSnaps = targetSnaps.filter((snap) => snap.exists);
  } else {
    let targetQuery = db.collection("products");
    if (scope === "category") targetQuery = targetQuery.where("category", "==", key);
    if (scope === "brand") targetQuery = targetQuery.where("brand", "==", key);
    if (scope === "sku") {
      const one = await db.collection("products").doc(key).get();
      targetSnaps = one.exists ? [one] : [];
    } else {
      const targetResult = await targetQuery.orderBy(admin.firestore.FieldPath.documentId()).get();
      targetSnaps = targetResult.docs;
    }
  }
  if (!targetSnaps.length) throw new HttpsError("failed-precondition", "Tidak ada SKU yang cocok dengan cakupan aturan.");
  if (scope !== "selection" && scope !== "sku" && targetSnaps.length !== affectedCount) {
    throw new HttpsError("aborted", "Jumlah SKU berubah saat pratinjau. Muat ulang pratinjau.");
  }
  const changes = [];
  for (const snap of targetSnaps) {
    const product = snap.data() || {};
    const oldPrice = await computeProductPrice(product, snap.id);
    const nextPrices = await computeMemberPriceMap(product, snap.id, {scope, key, rule});
    if (!nextPrices) throw new HttpsError("failed-precondition", `Harga hasil aturan untuk SKU ${snap.id} tidak valid.`);
    if (oldPrice && oldPrice.price > 0) changes.push(Math.abs((nextPrices.Silver - oldPrice.price) / oldPrice.price) * 100);
  }
  const averageChangePercent = changes.length ? changes.reduce((sum, value) => sum + value, 0) / changes.length : 0;
  if (averageChangePercent > 30 && data.allowLargePriceChange !== true) {
    throw new HttpsError("failed-precondition", `Perubahan harga rata-rata ${averageChangePercent.toFixed(1)}% melebihi batas 30%. Flag eksplisit diperlukan.`);
  }
  if (scope === "selection") {
    if (!skus.length || skus.length > MAX_BULK_SKUS) {
      throw new HttpsError("invalid-argument", "Pilih 1–150 SKU untuk edit massal.");
    }
    const snaps = targetSnaps;
    const batch = db.batch();
    const groupId = crypto.randomUUID();
    let updated = 0;
    for (const snap of snaps) {
      if (!snap.exists) continue;
      const product = snap.data() || {};
      const ruleRef = db.collection("pricing_rules").doc(ruleDocId("sku", snap.id));
      const previousSnap = await ruleRef.get();
      const previousRule = previousSnap.exists ? previousSnap.data() : null;
      const version = (safeInteger(previousRule && previousRule.version) ?? 0) + 1;
      const nextRule = {
        ...rule,
        ...(rule.startsAtMs > Date.now() && previousRule ? {fallbackRule: previousRule} : {}),
        scope: "sku",
        key: snap.id,
        version,
        activatedAt: null,
        disableLossProducts: data.disableLossProducts === true,
        updatedBy: actor.uid,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      const oldPrice = await computeProductPrice(product, snap.id);
      const oldMemberPrices = await computeMemberPriceMap(product, snap.id);
      const nextMemberPrices = await computeMemberPriceMap(product, snap.id, {
        scope: "sku", key: snap.id, rule: nextRule,
      });
      const nextPrice = nextMemberPrices ? {price: nextMemberPrices.Silver} : null;
      if (!nextPrice) throw new HttpsError("failed-precondition", `Harga hasil aturan untuk SKU ${snap.id} tidak valid.`);
      const historyRef = db.collection("price_history").doc();
      batch.set(ruleRef, nextRule);
      batch.set(historyRef, {
        groupId, sku: snap.id, productName: cleanText(product.product_name || product.productName, 200),
        scope: "sku", key: snap.id, ruleId: ruleRef.id, previousRule,
        nextRuleVersion: version, oldPrice: oldPrice ? oldPrice.price : null,
        newPrice: nextPrice ? nextPrice.price : null, cost: safeInteger(product.cost ?? product.price),
        oldMemberPrices, newMemberPrices: nextMemberPrices,
        action: "MARGIN_RULE_UPDATED", actorUid: actor.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      if (nextPrice && rule.startsAtMs <= Date.now()) {
        const productPatch = {
          legacySellingPrice: safeInteger(product.legacySellingPrice) ?? (oldPrice ? oldPrice.price : nextPrice.price),
          sellingPrice: nextPrice.price, selling_price: nextPrice.price,
          margin: nextPrice.price - (safeInteger(product.cost ?? product.price) ?? 0), memberPrices: nextMemberPrices,
          pricingRuleId: ruleRef.id, pricingRuleVersion: version,
          priceUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
        };
        if (data.disableLossProducts === true &&
            Object.values(nextMemberPrices || {}).some((price) => price <= (safeInteger(product.cost ?? product.price) ?? 0))) {
          productPatch.active = false;
          productPatch.priceDisabledReason = "BELOW_COST";
          productPatch.priceDisabledAt = admin.firestore.FieldValue.serverTimestamp();
        }
        batch.set(snap.ref, productPatch, {merge: true});
      }
      updated++;
    }
    batch.set(db.collection("audit_logs").doc(), {
      action: "PRICING_BULK_SKU_UPDATED", actorUid: actor.uid, actorRole: actor.role,
      resourcePath: "pricing_rules", groupId, skuCount: updated,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await batch.commit();
    invalidatePricingRuleCache();
    return {success: true, groupId, updated};
  }
  const ruleRef = db.collection("pricing_rules").doc(ruleDocId(scope, key));
  const previousSnap = await ruleRef.get();
  const previousRule = previousSnap.exists ? previousSnap.data() : null;
  const version = (safeInteger(previousRule && previousRule.version) ?? 0) + 1;
  const groupId = crypto.randomUUID();
  const nextRule = {
    ...rule,
    ...(rule.startsAtMs > Date.now() && previousRule ? {fallbackRule: previousRule} : {}),
    scope,
    key,
    version,
    activatedAt: null,
    disableLossProducts: data.disableLossProducts === true,
    updatedBy: actor.uid,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  const pendingWrites = [];
  const historyRefs = [];
  for (const snap of targetSnaps) {
    const product = snap.data() || {};
    const oldPrice = await computeProductPrice(product, snap.id);
    const oldMemberPrices = await computeMemberPriceMap(product, snap.id);
    const nextMemberPrices = await computeMemberPriceMap(product, snap.id, {scope, key, rule: nextRule});
    const nextPrice = nextMemberPrices ? {price: nextMemberPrices.Silver} : null;
    if (!nextPrice) throw new HttpsError("failed-precondition", `Harga hasil aturan untuk SKU ${snap.id} tidak valid.`);
    const historyRef = db.collection("price_history").doc();
    historyRefs.push(historyRef.id);
    const writes = [{
      ref: historyRef,
      data: {
        groupId, sku: snap.id,
        productName: cleanText(product.product_name || product.productName, 200),
        scope, key, ruleId: ruleRef.id, previousRule, nextRuleVersion: version,
        oldPrice: oldPrice ? oldPrice.price : null, newPrice: nextPrice.price,
        oldMemberPrices, newMemberPrices: nextMemberPrices,
        cost: safeInteger(product.cost ?? product.price),
        action: "MARGIN_RULE_UPDATED", actorUid: actor.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      },
    }];
    if (rule.startsAtMs <= Date.now()) {
      const productPatch = {
        legacySellingPrice: safeInteger(product.legacySellingPrice) ?? (oldPrice ? oldPrice.price : nextPrice.price),
        sellingPrice: nextPrice.price, selling_price: nextPrice.price,
        margin: nextPrice.price - (safeInteger(product.cost ?? product.price) ?? 0),
        memberPrices: nextMemberPrices, pricingRuleId: ruleRef.id,
        pricingRuleVersion: version, priceUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      if (data.disableLossProducts === true &&
          Object.values(nextMemberPrices).some((price) => price <= (safeInteger(product.cost ?? product.price) ?? 0))) {
        productPatch.active = false;
        productPatch.priceDisabledReason = "BELOW_COST";
        productPatch.priceDisabledAt = admin.firestore.FieldValue.serverTimestamp();
      }
      writes.push({ref: snap.ref, data: productPatch, merge: true});
    }
    pendingWrites.push(writes);
  }
  const auditRef = db.collection("audit_logs").doc();
  for (let offset = 0; offset < pendingWrites.length; offset += 200) {
    const batch = db.batch();
    if (offset === 0) batch.set(ruleRef, nextRule);
    for (const writes of pendingWrites.slice(offset, offset + 200)) {
      for (const write of writes) batch.set(write.ref, write.data, write.merge ? {merge: true} : undefined);
    }
    if (offset + 200 >= pendingWrites.length) {
      batch.set(auditRef, {
        action: "PRICING_RULE_UPDATED", actorUid: actor.uid, actorRole: actor.role,
        resourcePath: ruleRef.path, before: previousRule, after: nextRule,
        groupId, skuCount: historyRefs.length,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
  invalidatePricingRuleCache();
  return {success: true, groupId, updated: historyRefs.length, ruleVersion: version};
});

exports.adminRollbackPricing = onCall({region: REGION, timeoutSeconds: 60}, async (request) => {
  const actor = await requireFinance(request);
  const historyId = cleanText(request.data && request.data.historyId, 150);
  if (!historyId) throw new HttpsError("invalid-argument", "ID riwayat wajib diisi.");
  const historyRef = db.collection("price_history").doc(historyId);
  const rollbackRef = db.collection("price_history").doc();
  let history = null;
  let current = null;
  let ruleRef = null;

  await db.runTransaction(async (tx) => {
    const historySnap = await tx.get(historyRef);
    if (!historySnap.exists) throw new HttpsError("not-found", "Riwayat harga tidak ditemukan.");
    history = historySnap.data() || {};
    ruleRef = db.collection("pricing_rules").doc(cleanText(history.ruleId, 150));
    const currentSnap = await tx.get(ruleRef);
    current = currentSnap.exists ? currentSnap.data() || {} : null;
    if (!rollbackVersionMatches(current, history)) {
      throw new HttpsError("failed-precondition", "Aturan harga sudah berubah lagi; rollback ini tidak aman.");
    }
    if (history.previousRule) {
      tx.set(ruleRef, {...history.previousRule, version: current.version + 1,
        rolledBackAt: admin.firestore.FieldValue.serverTimestamp(), rolledBackBy: actor.uid});
    } else {
      tx.delete(ruleRef);
    }
    tx.set(rollbackRef, {
      groupId: history.groupId,
      sku: history.sku,
      scope: history.scope,
      ruleId: history.ruleId,
      action: "ROLLBACK",
      reversesHistoryId: historyId,
      previousRule: current,
      actorUid: actor.uid,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(db.collection("audit_logs").doc(), {
      action: "PRICING_RULE_ROLLBACK",
      actorUid: actor.uid,
      actorRole: actor.role,
      resourcePath: ruleRef.path,
      before: current,
      after: history.previousRule || null,
      reversesHistoryId: historyId,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });

  invalidatePricingRuleCache();
  await refreshProductPricesForScope(cleanText(history.scope, 20), cleanText(history.key, 120), actor.uid);
  return {success: true, rollbackHistoryId: rollbackRef.id};
});

exports.adminSetProductActive = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  const actor = await requireFinance(request);
  const sku = cleanText(request.data && request.data.sku, 120);
  const active = request.data && request.data.active;
  if (!sku || sku.includes("/") || typeof active !== "boolean") {
    throw new HttpsError("invalid-argument", "SKU atau status produk tidak valid.");
  }
  const ref = db.collection("products").doc(sku);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "Produk tidak ditemukan.");
  const product = snap.data() || {};
  if (active === true) {
    if (product.providerAvailable !== true) {
      throw new HttpsError("failed-precondition", "SKU belum tersedia dari provider.");
    }
    const memberPrices = await computeMemberPriceMap(product, sku);
    const cost = safeInteger(product.cost ?? product.price);
    if (!memberPrices || cost === null || Object.values(memberPrices).some((price) => price <= cost)) {
      throw new HttpsError("failed-precondition", "Harga jual semua level member harus menutup modal terlebih dahulu.");
    }
  }
  const batch = db.batch();
  batch.set(ref, {
    active,
    ...(active ? {priceDisabledReason: admin.firestore.FieldValue.delete()} : {}),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, {merge: true});
  batch.set(db.collection("price_history").doc(), {
    sku, action: "PRODUCT_ACTIVE_CHANGED", before: {active: product.active === true},
    after: {active}, actorUid: actor.uid,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  batch.set(db.collection("audit_logs").doc(), {
    action: "PRODUCT_ACTIVE_CHANGED", actorUid: actor.uid, actorRole: actor.role,
    resourcePath: ref.path, before: {active: product.active === true}, after: {active},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();
  return {success: true, active};
});

exports.adminUpdateProductDisplay = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  const actor = await requireFinance(request);
  const data = request.data || {};
  const sku = cleanText(data.sku, 120);
  const label = cleanText(data.label, 30);
  const displayOrder = safeInteger(data.displayOrder);
  const promoPrice = data.promoPrice == null || data.promoPrice === ""
    ? null : safeInteger(data.promoPrice);
  if (!sku || sku.includes("/") || !["", "Terlaris", "Promo", "Baru"].includes(label) ||
      displayOrder === null || displayOrder < 0 ||
      (promoPrice !== null && (promoPrice <= 0 || promoPrice > 1000000000))) {
    throw new HttpsError("invalid-argument", "Pengaturan tampilan produk tidak valid.");
  }
  const ref = db.collection("products").doc(sku);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "Produk tidak ditemukan.");
  const before = snap.data() || {};
  const currentPrice = safeInteger(before.sellingPrice ?? before.selling_price);
  if (promoPrice !== null && currentPrice !== null && promoPrice <= currentPrice) {
    throw new HttpsError("invalid-argument", "Harga coret harus lebih tinggi dari harga jual saat ini.");
  }
  const after = {priceLabel: label, displayOrder, promoPrice,
    updatedAt: admin.firestore.FieldValue.serverTimestamp()};
  const batch = db.batch();
  batch.set(ref, after, {merge: true});
  batch.set(db.collection("price_history").doc(), {
    sku, action: "DISPLAY_UPDATED", before: {
      priceLabel: before.priceLabel || "",
      displayOrder: safeInteger(before.displayOrder) ?? 0,
      promoPrice: safeInteger(before.promoPrice),
    },
    after: {priceLabel: label, displayOrder, promoPrice},
    actorUid: actor.uid,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  batch.set(db.collection("audit_logs").doc(), {
    action: "PRODUCT_DISPLAY_UPDATED", actorUid: actor.uid, actorRole: actor.role,
    resourcePath: ref.path, before: {
      priceLabel: before.priceLabel || "",
      displayOrder: safeInteger(before.displayOrder) ?? 0,
      promoPrice: safeInteger(before.promoPrice),
    },
    after: {priceLabel: label, displayOrder, promoPrice},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();
  return {success: true};
});


exports.adminSetSkuMargin = onCall({region: REGION, timeoutSeconds: 45}, async (request) => {
  const actor = await requireFinance(request);
  const sku = cleanText(request.data && request.data.sku, 120);
  const margin = safeInteger(request.data && request.data.margin);
  if (!sku || sku.includes("/") || margin === null || margin < 0 || margin > 1000000000) {
    throw new HttpsError("invalid-argument", "SKU atau margin nominal tidak valid.");
  }
  const productRef = db.collection("products").doc(sku);
  const productSnap = await productRef.get();
  if (!productSnap.exists) throw new HttpsError("not-found", "Produk tidak ditemukan.");
  const product = productSnap.data() || {};
  const oldPrice = await computeProductPrice(product, sku);
  const oldMemberPrices = await computeMemberPriceMap(product, sku);
  const ruleRef = db.collection("pricing_rules").doc(ruleDocId("sku", sku));
  const previousSnap = await ruleRef.get();
  const previousRule = previousSnap.exists ? previousSnap.data() : null;
  const version = (safeInteger(previousRule && previousRule.version) ?? 0) + 1;
  const nextRule = {
    mode: "fixed", value: margin,
    rounding: safeInteger(previousRule && previousRule.rounding) ?? 0,
    memberMargins: previousRule && previousRule.memberMargins || {},
    startsAtMs: 0, activatedAt: null,
    disableLossProducts: previousRule && previousRule.disableLossProducts === true,
    scope: "sku", key: sku, version,
    updatedBy: actor.uid, updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  const nextMemberPrices = await computeMemberPriceMap(product, sku, {
    scope: "sku", key: sku, rule: nextRule,
  });
  if (!nextMemberPrices) throw new HttpsError("failed-precondition", "Harga hasil margin tidak valid.");
  const batch = db.batch();
  batch.set(ruleRef, nextRule);
  batch.set(productRef, {
    legacySellingPrice: safeInteger(product.legacySellingPrice) ?? (oldPrice ? oldPrice.price : nextMemberPrices.Silver),
    sellingPrice: nextMemberPrices.Silver,
    selling_price: nextMemberPrices.Silver,
    margin: nextMemberPrices.Silver - (safeInteger(product.cost ?? product.price) ?? 0),
    memberPrices: nextMemberPrices,
    pricingRuleId: ruleRef.id,
    pricingRuleVersion: version,
    priceUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, {merge: true});
  batch.set(db.collection("price_history").doc(), {
    groupId: crypto.randomUUID(), sku, action: "MARGIN_RULE_UPDATED", scope: "sku", key: sku,
    ruleId: ruleRef.id, previousRule, nextRuleVersion: version,
    oldPrice: oldPrice ? oldPrice.price : null, newPrice: nextMemberPrices.Silver,
    oldMemberPrices, newMemberPrices: nextMemberPrices,
    actorUid: actor.uid, createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  batch.set(db.collection("audit_logs").doc(), {
    action: "SKU_MARGIN_UPDATED", actorUid: actor.uid, actorRole: actor.role,
    resourcePath: productRef.path,
    before: {margin: safeInteger(product.margin), sellingPrice: oldPrice ? oldPrice.price : null},
    after: {margin, sellingPrice: nextMemberPrices.Silver},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();
  invalidatePricingRuleCache();
  return {success: true, oldPrice: oldPrice ? oldPrice.price : null,
    newPrice: nextMemberPrices.Silver, memberPrices: nextMemberPrices};
});

exports.adminPreviewProductImport = onCall({region: REGION, timeoutSeconds: 60}, async (request) => {
  await requireFinance(request);
  const items = Array.isArray(request.data && request.data.items) ? request.data.items : [];
  if (!items.length || items.length > MAX_BULK_SKUS) {
    throw new HttpsError("invalid-argument", "Impor dibatasi 1–150 produk per pratinjau.");
  }
  let normalized;
  try {
    normalized = normalizeImportItems(items);
  } catch (error) {
    throw new HttpsError("invalid-argument", error.message);
  }
  const snaps = await db.getAll(...normalized.map((item) => db.collection("products").doc(item.sku)));
  const preview = [];
  for (let i = 0; i < normalized.length; i++) {
    const item = normalized[i];
    const snap = snaps[i];
    if (!snap.exists) throw new HttpsError("not-found", `SKU ${item.sku} tidak ditemukan.`);
    const product = snap.data() || {};
    const current = await computeProductPrice(product, item.sku);
    const rule = item.margin === null ? null : {
      mode: "fixed", value: item.margin, rounding: 0, memberMargins: {}, startsAtMs: 0,
    };
    const next = rule ? await computeProductPrice(product, item.sku, "Silver", {
      scope: "sku", key: item.sku, rule,
    }) : current;
    if (item.promoPrice !== null && (!next || item.promoPrice <= next.price)) {
      throw new HttpsError("invalid-argument", `Harga coret SKU ${item.sku} harus di atas harga jual.`);
    }
    const warning = [];
    if (next && next.price <= (safeInteger(product.cost ?? product.price) ?? 0)) {
      warning.push("Harga jual tidak melebihi modal.");
    }
    if (product.providerAvailable !== true) warning.push("SKU sedang gangguan dari provider.");
    preview.push({
      sku: item.sku, margin: item.margin,
      oldPrice: current ? current.price : null,
      newPrice: next ? next.price : null,
      warning: warning.join(" "),
    });
  }
  return {items: preview, count: preview.length, hasWarnings: preview.some((item) => !!item.warning)};
});

exports.adminApplyProductImport = onCall({region: REGION, timeoutSeconds: 120}, async (request) => {
  if ((request.data || {}).confirmed !== true) {
    throw new HttpsError("failed-precondition", "Pratinjau impor harus dikonfirmasi.");
  }
  const actor = await requireFinance(request);
  const items = Array.isArray(request.data && request.data.items) ? request.data.items : [];
  if (!items.length || items.length > MAX_BULK_SKUS) {
    throw new HttpsError("invalid-argument", "Impor dibatasi 1–150 produk per operasi.");
  }
  let normalized;
  try {
    normalized = normalizeImportItems(items);
  } catch (error) {
    throw new HttpsError("invalid-argument", error.message);
  }
  const snaps = await db.getAll(...normalized.map((item) => db.collection("products").doc(item.sku)));
  const batch = db.batch();
  const groupId = crypto.randomUUID();
  let imported = 0;
  for (let i = 0; i < normalized.length; i++) {
    const item = normalized[i];
    const snap = snaps[i];
    if (!snap.exists) throw new HttpsError("not-found", `SKU ${item.sku} tidak ditemukan.`);
    const product = snap.data() || {};
    const current = await computeProductPrice(product, item.sku);
    const oldMemberPrices = await computeMemberPriceMap(product, item.sku);
    let nextMemberPrices = oldMemberPrices;
    let nextPrice = current;
    let ruleRef = null;
    let previousRule = null;
    let nextRuleVersion = null;
    if (item.margin !== null) {
      ruleRef = db.collection("pricing_rules").doc(ruleDocId("sku", item.sku));
      const previousSnap = await ruleRef.get();
      previousRule = previousSnap.exists ? previousSnap.data() : null;
      nextRuleVersion = (safeInteger(previousRule && previousRule.version) ?? 0) + 1;
      const nextRule = {
        mode: "fixed", value: item.margin, rounding: 0, memberMargins: {}, startsAtMs: 0,
        activatedAt: null, scope: "sku", key: item.sku, version: nextRuleVersion,
        updatedBy: actor.uid, updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      nextMemberPrices = await computeMemberPriceMap(product, item.sku, {
        scope: "sku", key: item.sku, rule: nextRule,
      });
      nextPrice = nextMemberPrices ? {price: nextMemberPrices.Silver} : null;
      if (!nextPrice || nextPrice.price <= (safeInteger(product.cost ?? product.price) ?? 0)) {
        throw new HttpsError("failed-precondition", `Margin Excel untuk SKU ${item.sku} tidak menutup modal.`);
      }
      batch.set(ruleRef, nextRule);
    }
    if (item.promoPrice !== null && (!nextPrice || item.promoPrice <= nextPrice.price)) {
      throw new HttpsError("invalid-argument", `Harga coret SKU ${item.sku} harus di atas harga jual.`);
    }
    const patch = {
      priceLabel: item.label, displayOrder: item.displayOrder, promoPrice: item.promoPrice,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (item.margin !== null && nextPrice) {
      patch.legacySellingPrice = safeInteger(product.legacySellingPrice) ?? (current ? current.price : nextPrice.price);
      patch.sellingPrice = nextPrice.price;
      patch.selling_price = nextPrice.price;
      patch.margin = nextPrice.price - (safeInteger(product.cost ?? product.price) ?? 0);
      patch.memberPrices = nextMemberPrices;
      patch.pricingRuleId = ruleRef.id;
      patch.pricingRuleVersion = nextRuleVersion;
      patch.priceUpdatedAt = admin.firestore.FieldValue.serverTimestamp();
    }
    batch.set(snap.ref, patch, {merge: true});
    batch.set(db.collection("price_history").doc(), {
      groupId, sku: item.sku,
      action: item.margin !== null ? "MARGIN_RULE_UPDATED" : "DISPLAY_IMPORTED",
      scope: item.margin !== null ? "sku" : null,
      key: item.margin !== null ? item.sku : null,
      ruleId: ruleRef ? ruleRef.id : null,
      previousRule,
      nextRuleVersion,
      oldPrice: current ? current.price : null,
      newPrice: nextPrice ? nextPrice.price : null,
      oldMemberPrices,
      newMemberPrices: nextMemberPrices,
      actorUid: actor.uid,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    imported++;
  }
  batch.set(db.collection("audit_logs").doc(), {
    action: "PRODUCT_CATALOG_EXCEL_IMPORT", actorUid: actor.uid, actorRole: actor.role,
    resourcePath: "products", groupId, skuCount: imported,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();
  invalidatePricingRuleCache();
  return {success: true, imported, groupId};
});

exports.adminListPriceHistory = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  await requireFinance(request);
  const pageSize = Math.min(Math.max(safeInteger(request.data && request.data.pageSize) || 25, 1), 50);
  const sku = cleanText(request.data && request.data.sku, 120);
  let query = db.collection("price_history");
  if (sku) query = query.where("sku", "==", sku);
  query = query.orderBy("createdAt", "desc").orderBy(admin.firestore.FieldPath.documentId(), "desc");
  const cursor = request.data && request.data.cursor;
  if (cursor && typeof cursor.createdAtMs === "number" && typeof cursor.id === "string") {
    query = query.startAfter(admin.firestore.Timestamp.fromMillis(cursor.createdAtMs), cursor.id);
  }
  const snap = await query.limit(pageSize + 1).get();
  const page = snap.docs.slice(0, pageSize);
  return {
    items: page.map((doc) => {
      const d = doc.data() || {};
      return {id: doc.id, sku: d.sku || "", action: d.action || "", oldPrice: d.oldPrice ?? null,
        newPrice: d.newPrice ?? null, actorUid: d.actorUid || "", createdAtMs:
          d.createdAt && typeof d.createdAt.toMillis === "function" ? d.createdAt.toMillis() : null};
    }),
    nextCursor: snap.docs.length > pageSize && page.length
      ? {createdAtMs: page[page.length - 1].get("createdAt")?.toMillis() || 0, id: page[page.length - 1].id}
      : null,
  };
});

async function trustedPrice(product, memberLevel = "Silver") {
  const data = product && typeof product.data === "function" ? product.data() || {} : product || {};
  const sku = cleanText(product && product.id, 120);
  if (!sku) return null;
  const resolvedRule = await resolveRule(data, sku);
  const result = trustedPriceResult(data, memberLevel, resolvedRule);
  if (result && result.price === null && resolvedRule) result.ruleId = resolvedRule._id || null;
  return result;
}

async function markBelowCostProduct(product) {
  if (product && product.ref && typeof product.ref.set === "function") {
    await product.ref.set({
      active: false,
      priceDisabledReason: "BELOW_COST",
      priceDisabledAt: admin.firestore.FieldValue.serverTimestamp(),
    }, {merge: true});
  }
}

Object.defineProperty(exports, "trustedPrice", {value: trustedPrice, enumerable: false});
Object.defineProperty(exports, "markBelowCostProduct", {value: markBelowCostProduct, enumerable: false});
Object.defineProperty(exports, "__pricingTestHelpers", {value: {
  safeInteger, ruleDocId, normalizeRule, calculatePrice, mapProviderProduct, normalizeMemberLevel,
  effectiveRule, resolveRuleFromLookup, validateFinanceToken, rollbackVersionMatches,
  normalizeImportItems, trustedPriceResult, tryAcquireSyncLock,
}, enumerable: false});
