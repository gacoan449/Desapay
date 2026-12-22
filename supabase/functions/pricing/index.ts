import { createHash, randomUUID } from "node:crypto";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import {
  commitWrites, createWrite, decodeDocument, documentId, getDocument,
  listDocuments, queryDocuments, updateWrite,
} from "../_shared/firestore_rest.ts";
import {
  calculatePrice, cleanText, normalizeRule, resolveRuleFromLookup, safeInteger, trustedPriceResult, PricingRule,
} from "./pricing_engine.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const MAX_PAGE_SIZE = 50;
const MAX_SYNC_BATCH = 150;
const corsHeaders = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
};
type Json = Record<string, unknown>;
type Session = { uid: string; claims: Record<string, unknown> };
type Actor = { uid: string; role: "finance" | "super_admin" };
function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: corsHeaders });
}
function fail(message: string, status = 400): Response {
  return json({ error: message }, status);
}
function ruleId(scope: string, key = ""): string {
  if (scope === "global") return "global";
  const normalized = scope === "sku" ? key : key.toLowerCase();
  const hash = createHash("sha256").update(normalized).digest("hex");
  return `${scope}_${hash}`;
}
async function authenticate(request: Request): Promise<Session | Response> {
  const match = request.headers.get("authorization")?.match(/^Bearer\s+(.+)$/i);
  if (!match) return fail("unauthorized", 401);
  const claims = await verifyFirebaseIdToken(match[1], { projectId: PROJECT_ID });
  if (!claims) return fail("unauthorized", 401);
  return { uid: claims.sub, claims };
}
function isResponse(value: Session | Response): value is Response {
  return value instanceof Response;
}
function financeActor(session: Session): Actor | null {
  const role = session.claims.adminRole;
  const firebase = session.claims.firebase && typeof session.claims.firebase === "object"
    ? session.claims.firebase as Record<string, unknown> : {};
  if ((role !== "finance" && role !== "super_admin") || firebase.sign_in_second_factor !== "totp") return null;
  return { uid: session.uid, role };
}
async function readProduct(sku: string): Promise<{ id: string; data: Json; updateTime: string } | null> {
  const doc = await getDocument(`products/${encodeURIComponent(sku)}`);
  if (!doc) return null;
  return { id: documentId(doc), data: decodeDocument(doc) as Json, updateTime: doc.updateTime || "" };
}
async function readRule(scope: string, key: string): Promise<Json | null> {
  const doc = await getDocument(`pricing_rules/${ruleId(scope, key)}`);
  return doc ? decodeDocument(doc) as Json : null;
}
function providerProduct(row: Json): Json | null {
  const sku = cleanText(row.buyer_sku_code, 120);
  const cost = safeInteger(row.price);
  if (!sku || sku.includes("/") || cost === null || cost < 0) return null;
  return {
    sku, product_name: cleanText(row.product_name, 200),
    category: cleanText(row.category, 80), brand: cleanText(row.brand, 100),
    type: cleanText(row.type, 60),
    seller_product_status: row.seller_product_status === true,
    buyer_product_status: row.buyer_product_status === true,
    providerAvailable: row.seller_product_status === true && row.buyer_product_status === true,
    desc: cleanText(row.desc, 500), price: cost, cost,
  };
}
async function digiflazzPriceList(): Promise<Json[]> {
  const username = Deno.env.get("DIGIFLAZZ_USERNAME") || "";
  const apiKey = Deno.env.get("DIGIFLAZZ_API_KEY") || "";
  if (!username || !apiKey) throw new Error("digiflazz_credentials_missing");
  const sign = createHash("md5").update(username + apiKey + "pricelist", "utf8").digest("hex");
  const response = await fetch("https://api.digiflazz.com/v1/price-list", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ cmd: "prepaid", username, sign }),
  });
  const raw = await response.text();
  if (!response.ok) throw new Error(`digiflazz_http_${response.status}`);
  let payload: Json;
  try { payload = JSON.parse(raw) as Json; } catch { throw new Error("digiflazz_invalid_json"); }
  const data = payload.data;
  const rows = Array.isArray(data) ? data : data && typeof data === "object" && Array.isArray((data as Json).data)
    ? (data as Json).data as unknown[] : null;
  if (!rows) throw new Error("digiflazz_invalid_price_list");
  return rows.filter((row): row is Json => !!row && typeof row === "object" && !Array.isArray(row));
}
async function acquireSyncLock(owner: string): Promise<boolean> {
  const state = await getDocument("settings/pricing_sync");
  const data = state ? decodeDocument(state) as Json : {};
  const until = safeInteger(data.lockUntil) ?? 0;
  if (until > Date.now()) return false;
  const next = { lockOwner: owner, lockUntil: Date.now() + 180_000, lockStartedAt: new Date().toISOString() };
  const write = state
    ? updateWrite("settings", "pricing_sync", next, state.updateTime || "")
    : createWrite("settings", "pricing_sync", next);
  await commitWrites([write]);
  return true;
}
async function releaseSyncLock(owner: string): Promise<void> {
  const state = await getDocument("settings/pricing_sync");
  if (!state) return;
  const data = decodeDocument(state) as Json;
  if (data.lockOwner !== owner) return;
  await commitWrites([updateWrite("settings", "pricing_sync", {
    lockOwner: null, lockUntil: 0, lockReleasedAt: new Date().toISOString(),
  }, state.updateTime || "")]);
}
async function syncProducts(actor: Actor, force: boolean): Promise<Json> {
  const owner = randomUUID();
  if (!await acquireSyncLock(owner)) return { success: true, skipped: true, reason: "in_progress" };
  try {
    const state = await getDocument("settings/pricing_sync");
    const stateData = state ? decodeDocument(state) as Json : {};
    const lastSync = safeInteger(stateData.lastSyncAtMs);
    if (!force && lastSync !== null && Date.now() - lastSync < 86_400_000) {
      return { success: true, skipped: true, lastSyncAtMs: lastSync };
    }
    const rows = await digiflazzPriceList();
    const mapped = rows.map(providerProduct).filter((item): item is Json => item !== null);
    if (!mapped.length) throw new Error("empty_or_invalid_price_list");
    let created = 0, updated = 0;
    for (let offset = 0; offset < mapped.length; offset += MAX_SYNC_BATCH) {
      const writes: Json[] = [];
      for (const item of mapped.slice(offset, offset + MAX_SYNC_BATCH)) {
        const sku = String(item.sku);
        const old = await readProduct(sku);
        const p = old?.data || {};
        const oldCost = safeInteger(p.cost ?? p.price);
        const oldSell = safeInteger(p.sellingPrice ?? p.selling_price);
        const margin = safeInteger(p.margin) ?? (oldSell !== null && oldCost !== null ? oldSell - oldCost : 0);
        const baseline = (safeInteger(item.cost) || 0) + margin;
        const next: Json = {
          ...item, name: item.product_name,
          active: old ? p.active !== false : item.providerAvailable === true,
          isTest: p.isTest === true, margin, sellingPrice: baseline, selling_price: baseline,
          priceLabel: p.priceLabel || "", displayOrder: safeInteger(p.displayOrder) ?? 0,
          promoPrice: safeInteger(p.promoPrice), lastPriceSyncAt: new Date().toISOString(),
          priceSyncSource: force ? "manual" : "auto_on_finance_open",
          updatedAt: new Date().toISOString(),
        };
        // Preserve existing legacy fallback until pricing rules are ported in the next slice.
        next.legacySellingPrice = safeInteger(p.legacySellingPrice) ?? oldSell ?? baseline;
        const fields = Object.fromEntries(Object.entries(next).filter(([, v]) => v !== undefined));
        writes.push(old
          ? updateWrite("products", sku, fields, old.updateTime)
          : createWrite("products", sku, fields));
        if (old) updated++; else created++;
      }
      await commitWrites(writes);
    }
    const finished = await getDocument("settings/pricing_sync");
    if (finished) await commitWrites([updateWrite("settings", "pricing_sync", {
      lastSyncAtMs: Date.now(), lastSyncAt: new Date().toISOString(),
      lastSyncSource: force ? "manual" : "auto_on_finance_open",
    }, finished.updateTime || "")]);
    await commitWrites([createWrite("audit_logs", randomUUID(), {
      action: "PRODUCT_PRICE_SYNC", actorUid: actor.uid, actorRole: actor.role,
      resourcePath: "products", after: { received: rows.length, valid: mapped.length, created, updated },
      createdAt: new Date().toISOString(),
    })]);
    return { success: true, skipped: false, received: rows.length, valid: mapped.length, created, updated };
  } finally {
    await releaseSyncLock(owner);
  }
}
async function catalogPrices(data: Json): Promise<Json> {
  const raw = Array.isArray(data.skus) ? data.skus : [];
  const skus = [...new Set(raw.map((v) => cleanText(v, 120)).filter((v) => v && !v.includes("/")))];
  if (!skus.length || skus.length > MAX_SYNC_BATCH) throw new Error("invalid_catalog_sku_count");
  const items: Json[] = [];
  for (const sku of skus) {
    const product = await readProduct(sku);
    if (!product) continue;
    const p = product.data;
    const rules = {
      sku: await readRule("sku", sku),
      brand: await readRule("brand", cleanText(p.brand, 100)),
      category: await readRule("category", cleanText(p.category, 80)),
      global: await readRule("global", ""),
    };
    let resolved = null;
    for (const scope of ["sku", "brand", "category", "global"] as const) {
      const candidate = rules[scope];
      if (!candidate) continue;
      const starts = safeInteger(candidate.startsAtMs) ?? 0;
      const effective = starts > Date.now() ? candidate.fallbackRule : candidate;
      if (!effective || typeof effective !== "object") continue;
      try {
        resolved = { rule: normalizeRule(effective) as PricingRule, scope, key: scope === "sku" ? sku : scope === "brand" ? cleanText(p.brand, 100) : scope === "category" ? cleanText(p.category, 80) : "" };
      } catch { continue; }
      break;
    }
    const result = trustedPriceResult(p, "Silver", resolved);
    if (!result || result.price === null) {
      items.push({ sku, sellingPrice: null, providerAvailable: p.providerAvailable !== false,
        active: false, priceUnavailableReason: result?.reason || "INVALID_PRICE" });
      continue;
    }
    const levels = ["Silver", "Gold", "Platinum", "Diamond"] as const;
    const memberPrices: Json = {};
    for (const level of levels) {
      const price = trustedPriceResult(p, level, resolved);
      memberPrices[level] = price && price.price !== null ? price.price : null;
    }
    items.push({ sku, sellingPrice: result.price, memberPrices,
      providerAvailable: p.providerAvailable !== false, active: p.active !== false });
  }
  return { items };
}
async function adminListProducts(data: Json): Promise<Json> {
  const pageSize = safeInteger(data.pageSize || 25);
  if (pageSize === null || pageSize < 1 || pageSize > MAX_PAGE_SIZE) throw new Error("invalid_page_size");
  const filters: Array<{field:string;value:unknown}> = [];
  const category = cleanText(data.category, 80), brand = cleanText(data.brand, 100), status = cleanText(data.status, 30);
  if (category) filters.push({field:"category",value:category});
  if (brand) filters.push({field:"brand",value:brand});
  if (status === "available") filters.push({field:"providerAvailable",value:true});
  if (status === "unavailable") filters.push({field:"providerAvailable",value:false});
  const docs = await queryDocuments("products", filters, 1000);
  const prefix = cleanText(data.skuPrefix, 120), cursor = cleanText(data.cursor, 1500);
  const ordered = docs.map((doc) => ({ id: documentId(doc), data: decodeDocument(doc) as Json, updateTime: doc.updateTime || "" }))
    .filter((doc) => (!prefix || doc.id.startsWith(prefix)) && (!cursor || doc.id > cursor))
    .sort((a,b) => a.id.localeCompare(b.id));
  const page = ordered.slice(0, pageSize + 1);
  const items: Json[] = [];
  for (const doc of page.slice(0, pageSize)) {
    const p = doc.data, cost = safeInteger(p.cost ?? p.price);
    const rules = { sku: await readRule("sku", doc.id), brand: await readRule("brand", cleanText(p.brand,100)),
      category: await readRule("category", cleanText(p.category,80)), global: await readRule("global","") };
    let resolved = null;
    for (const scope of ["sku","brand","category","global"] as const) {
      const candidate=rules[scope]; if(candidate){const effective=(safeInteger(candidate.startsAtMs)??0)>Date.now()?candidate.fallbackRule:candidate;if(effective&&typeof effective==="object"){try{resolved={rule:normalizeRule(effective) as PricingRule,scope,key:scope==="sku"?doc.id:scope==="brand"?cleanText(p.brand,100):scope==="category"?cleanText(p.category,80):""};break;}catch{/* Ignore malformed persisted rule and continue precedence. */}}}
    }
    const price = trustedPriceResult(p,"Silver",resolved);
    const memberPrices: Json = {};
    for (const level of ["Silver","Gold","Platinum","Diamond"] as const) {
      const value=trustedPriceResult(p,level,resolved); memberPrices[level]=value && value.price!==null?value.price:null;
    }
    const sellingPrice=price?.price ?? safeInteger(p.sellingPrice ?? p.selling_price);
    items.push({sku:doc.id,name:cleanText(p.product_name||p.productName||p.name,200),category:cleanText(p.category,80),
      brand:cleanText(p.brand,100),cost,status:p.providerAvailable===true?"available":"unavailable",active:p.active!==false,
      label:cleanText(p.priceLabel,30),displayOrder:safeInteger(p.displayOrder)??0,promoPrice:safeInteger(p.promoPrice),
      sellingPrice,margin:cost!==null&&sellingPrice!==null?sellingPrice-cost:safeInteger(p.margin)??0,memberPrices});
  }
  return { items, nextCursor: page.length > pageSize ? page[pageSize-1].id : null };
}

async function resolveStoredRule(product: Json, sku: string, override: {scope:"sku"|"brand"|"category"|"global";key:string;rule:PricingRule}|null = null) {
  return await resolveRuleFromLookup(product, sku, async (scope, key) => await readRule(scope, key) as PricingRule | null, override);
}
async function memberPriceMap(product: Json, sku: string, override: {scope:"sku"|"brand"|"category"|"global";key:string;rule:PricingRule}|null = null): Promise<Record<string, number> | null> {
  const cost = safeInteger(product.cost ?? product.price);
  if (cost === null || cost < 0) return null;
  const resolved = await resolveStoredRule(product, sku, override);
  const levels = ["Silver", "Gold", "Platinum", "Diamond"] as const;
  const output: Record<string, number> = {};
  if (resolved) {
    for (const level of levels) {
      const price = calculatePrice(cost, resolved.rule, level);
      if (price === null) return null;
      output[level] = price;
    }
  } else {
    const legacy = safeInteger(product.legacySellingPrice ?? product.sellingPrice ?? product.selling_price);
    const margin = safeInteger(product.margin) ?? 0;
    const price = legacy !== null && legacy > 0 ? legacy : cost + margin;
    if (!Number.isSafeInteger(price) || price <= 0) return null;
    for (const level of levels) output[level] = price;
  }
  return output;
}
async function setProductActive(actor: Actor, data: Json): Promise<Json> {
  const sku = cleanText(data.sku, 120), active = data.active;
  if (!sku || sku.includes("/") || typeof active !== "boolean") throw new Error("invalid_product_status");
  const product = await readProduct(sku);
  if (!product) throw new Error("product_not_found");
  if (active) {
    if (product.data.providerAvailable !== true) throw new Error("provider_unavailable");
    const prices = await memberPriceMap(product.data, sku);
    const cost = safeInteger(product.data.cost ?? product.data.price);
    if (!prices || cost === null || Object.values(prices).some((price) => price <= cost)) throw new Error("price_not_above_cost");
  }
  const before = { active: product.data.active === true };
  const after = { active };
  await commitWrites([
    updateWrite("products", sku, { active, ...(active ? { priceDisabledReason: null } : {}), updatedAt: new Date().toISOString() }, product.updateTime),
    createWrite("price_history", randomUUID(), { sku, action: "PRODUCT_ACTIVE_CHANGED", before, after, actorUid: actor.uid, createdAt: new Date().toISOString() }),
    createWrite("audit_logs", randomUUID(), { action: "PRODUCT_ACTIVE_CHANGED", actorUid: actor.uid, actorRole: actor.role, resourcePath: `products/${sku}`, before, after, createdAt: new Date().toISOString() }),
  ]);
  return { success: true, active };
}
async function updateProductDisplay(actor: Actor, data: Json): Promise<Json> {
  const sku = cleanText(data.sku, 120), label = cleanText(data.label, 30);
  const displayOrder = safeInteger(data.displayOrder);
  const promoPrice = data.promoPrice == null || data.promoPrice === "" ? null : safeInteger(data.promoPrice);
  if (!sku || sku.includes("/") || !["", "Terlaris", "Promo", "Baru"].includes(label) ||
      displayOrder === null || displayOrder < 0 ||
      (promoPrice !== null && (promoPrice <= 0 || promoPrice > 1_000_000_000)) ||
      (data.promoPrice != null && data.promoPrice !== "" && promoPrice === null)) throw new Error("invalid_product_display");
  const product = await readProduct(sku);
  if (!product) throw new Error("product_not_found");
  const currentPrice = safeInteger(product.data.sellingPrice ?? product.data.selling_price);
  if (promoPrice !== null && currentPrice !== null && promoPrice <= currentPrice) throw new Error("promo_price_must_exceed_selling_price");
  const before = { priceLabel: product.data.priceLabel || "", displayOrder: safeInteger(product.data.displayOrder) ?? 0, promoPrice: safeInteger(product.data.promoPrice) };
  const after = { priceLabel: label, displayOrder, promoPrice };
  await commitWrites([
    updateWrite("products", sku, { ...after, updatedAt: new Date().toISOString() }, product.updateTime),
    createWrite("price_history", randomUUID(), { sku, action: "DISPLAY_UPDATED", before, after, actorUid: actor.uid, createdAt: new Date().toISOString() }),
    createWrite("audit_logs", randomUUID(), { action: "PRODUCT_DISPLAY_UPDATED", actorUid: actor.uid, actorRole: actor.role, resourcePath: `products/${sku}`, before, after, createdAt: new Date().toISOString() }),
  ]);
  return { success: true };
}
async function setSkuMargin(actor: Actor, data: Json): Promise<Json> {
  const sku = cleanText(data.sku, 120), margin = safeInteger(data.margin);
  if (!sku || sku.includes("/") || margin === null || margin < 0 || margin > 1_000_000_000) throw new Error("invalid_sku_margin");
  const product = await readProduct(sku);
  if (!product) throw new Error("product_not_found");
  const previous = await readRule("sku", sku);
  const version = (safeInteger(previous?.version) ?? 0) + 1;
  const nextRule = normalizeRule({
    mode: "fixed", value: margin, rounding: safeInteger(previous?.rounding) ?? 0,
    memberMargins: previous?.memberMargins || {}, startsAtMs: 0,
    disableLossProducts: previous?.disableLossProducts === true,
    scope: "sku", key: sku, version, updatedBy: actor.uid, updatedAt: new Date().toISOString(),
  });
  const oldPrice = trustedPriceResult(product.data, "Silver", await resolveStoredRule(product.data, sku));
  const nextPrices = await memberPriceMap(product.data, sku, { scope: "sku", key: sku, rule: nextRule });
  const cost = safeInteger(product.data.cost ?? product.data.price);
  if (!nextPrices || cost === null || Object.values(nextPrices).some((price) => price <= cost)) throw new Error("price_not_above_cost");
  const ruleDocumentId = ruleId("sku", sku);
  const ruleDoc = await getDocument(`pricing_rules/${ruleDocumentId}`);
  const historyId = randomUUID(), auditId = randomUUID();
  const writes = [
    ruleDoc ? updateWrite("pricing_rules", ruleDocumentId, nextRule, ruleDoc.updateTime || "") : createWrite("pricing_rules", ruleDocumentId, nextRule),
    updateWrite("products", sku, {
      legacySellingPrice: safeInteger(product.data.legacySellingPrice) ?? (oldPrice?.price ?? nextPrices.Silver),
      sellingPrice: nextPrices.Silver, selling_price: nextPrices.Silver,
      margin: nextPrices.Silver - cost, memberPrices: nextPrices,
      pricingRuleId: ruleDocumentId, pricingRuleVersion: version,
      priceUpdatedAt: new Date().toISOString(), updatedAt: new Date().toISOString(),
    }, product.updateTime),
    createWrite("price_history", historyId, {
      groupId: randomUUID(), sku, action: "MARGIN_RULE_UPDATED", scope: "sku", key: sku,
      ruleId: ruleDocumentId, previousRule: previous, nextRuleVersion: version,
      oldPrice: oldPrice?.price ?? null, newPrice: nextPrices.Silver,
      oldMemberPrices: product.data.memberPrices || null, newMemberPrices: nextPrices,
      actorUid: actor.uid, createdAt: new Date().toISOString(),
    }),
    createWrite("audit_logs", auditId, {
      action: "SKU_MARGIN_UPDATED", actorUid: actor.uid, actorRole: actor.role,
      resourcePath: `products/${sku}`, before: { margin: safeInteger(product.data.margin), sellingPrice: oldPrice?.price ?? null },
      after: { margin, sellingPrice: nextPrices.Silver }, createdAt: new Date().toISOString(),
    }),
  ];
  await commitWrites(writes);
  return { success: true, oldPrice: oldPrice?.price ?? null, newPrice: nextPrices.Silver, memberPrices: nextPrices };
}
async function listPriceHistory(data: Json): Promise<Json> {
  const pageSize = Math.min(Math.max(safeInteger(data.pageSize) || 25, 1), 50);
  const sku = cleanText(data.sku, 120);
  const docs = await queryDocuments("price_history", sku ? [{field:"sku",value:sku}] : [], pageSize + 1, undefined, {field:"createdAt",direction:"DESCENDING"});
  const items = docs.slice(0,pageSize).map((doc) => {
    const d=decodeDocument(doc) as Json;
    const timestamp=typeof d.createdAt==="string"?Date.parse(d.createdAt):NaN;
    return {id:documentId(doc),sku:d.sku||"",action:d.action||"",oldPrice:d.oldPrice??null,newPrice:d.newPrice??null,
      actorUid:d.actorUid||"",createdAtMs:Number.isFinite(timestamp)?timestamp:null};
  });
  return {items,nextCursor:docs.length>pageSize?{createdAtMs:items[items.length-1]?.createdAtMs||0,id:items[items.length-1]?.id||""}:null};
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return fail("method_not_allowed", 405);
  let body: Json;
  try { body = await request.json() as Json; } catch { return fail("invalid_json"); }
  const action = cleanText(body.action, 60);
  const data = body.data && typeof body.data === "object" && !Array.isArray(body.data) ? body.data as Json : {};
  const actorOrResponse = await authenticate(request);
  if (isResponse(actorOrResponse)) return actorOrResponse;
  const session = actorOrResponse;
  const actor = financeActor(session);
  try {
    if (action === "catalog_prices") return json(await catalogPrices(data));
    if (action === "admin_list_products") {
      if (!actor) return fail("forbidden", 403);
      return json(await adminListProducts(data));
    }
    if (action === "sync_products") {
      if (!actor) return fail("forbidden", 403);
      const force = data.force === true;
      return json(await syncProducts(actor, force));
    }
    if (action === "set_product_active" || action === "update_product_display" || action === "set_sku_margin" || action === "list_price_history") {
      if (!actor) return fail("forbidden", 403);
      if (action === "set_product_active") return json(await setProductActive(actor, data));
      if (action === "update_product_display") return json(await updateProductDisplay(actor, data));
      if (action === "set_sku_margin") return json(await setSkuMargin(actor, data));
      return json(await listPriceHistory(data));
    }
    return fail("pricing_action_not_implemented", 501);
  } catch (error) {
    const message = error instanceof Error ? error.message : "pricing_request_failed";
    const status = message.includes("not_found") ? 404 : message.includes("forbidden") ? 403 : 400;
    return fail(message, status);
  }
});
