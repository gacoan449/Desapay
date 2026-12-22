import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { createHash, randomUUID } from "node:crypto";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import {
  beginTransaction, commitTransaction, commitWrites, createWrite, decodeDocument, deleteWrite,
  documentId, getDocument, getDocuments, queryDocuments, rollbackTransaction, updateWrite,
} from "../_shared/firestore_rest.ts";
import {
  calculatePrice, cleanText, normalizeImportItems, normalizeRule, resolveRuleFromLookup, safeInteger, PricingRule,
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
type Session = { uid: string; claims: Record<string, unknown>; idToken: string };
type Actor = { uid: string; role: "finance" | "super_admin" };
function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: corsHeaders });
}
function fail(message: string, status = 400): Response {
  return json({ error: message }, status);
}
const pricingRuleCache = new Map<string, { value: Json | null; expiresAt: number }>();
let pricingRuleCachePrimedUntil = 0;
function invalidatePricingRuleCache(): void {
  pricingRuleCache.clear();
  pricingRuleCachePrimedUntil = 0;
}
async function primePricingRuleCache(): Promise<void> {
  const now = Date.now();
  if (pricingRuleCachePrimedUntil > now) return;
  const docs = await queryDocuments("pricing_rules", [], 5001);
  if (docs.length > 5000) throw new Error("pricing_rule_catalog_exceeds_safe_limit");
  const expiresAt = now + 45_000;
  for (const doc of docs) {
    pricingRuleCache.set(documentId(doc), { value: decodeDocument(doc) as Json, expiresAt });
  }
  pricingRuleCachePrimedUntil = expiresAt;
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
  return { uid: claims.sub, claims, idToken: match[1] };
}
function isResponse(value: Session | Response): value is Response {
  return value instanceof Response;
}
async function financeActor(session: Session): Promise<Actor | null> {
  const role = session.claims.adminRole;
  const firebase = session.claims.firebase && typeof session.claims.firebase === "object"
    ? session.claims.firebase as Record<string, unknown> : {};
  if ((role !== "finance" && role !== "super_admin") || firebase.sign_in_second_factor !== "totp") return null;

  // Match the legacy callable's live custom-claim check; a stale token alone
  // must not keep Finance/Super Admin access after claims have been revoked.
  const apiKey = Deno.env.get("FIREBASE_WEB_API_KEY") || "";
  if (!apiKey) throw new Error("firebase_current_claim_verification_not_configured");
  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`,
    { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ idToken: session.idToken }) },
  );
  if (!response.ok) throw new Error("firebase_current_claim_lookup_failed");
  const payload = await response.json() as Json;
  const user = Array.isArray(payload.users) ? payload.users[0] as Json | undefined : undefined;
  if (!user || user.localId !== session.uid || user.disabled === true) return null;
  let customAttributes = user.customAttributes;
  if (typeof customAttributes === "string") {
    try { customAttributes = JSON.parse(customAttributes); } catch { return null; }
  }
  if (!customAttributes || typeof customAttributes !== "object" ||
      (customAttributes as Json).adminRole !== role) return null;
  return { uid: session.uid, role };
}
async function readProduct(sku: string): Promise<{ id: string; data: Json; updateTime: string } | null> {
  const doc = await getDocument(`products/${encodeURIComponent(sku)}`);
  if (!doc) return null;
  return { id: documentId(doc), data: decodeDocument(doc) as Json, updateTime: doc.updateTime || "" };
}
async function readRule(scope: string, key: string): Promise<Json | null> {
  await primePricingRuleCache();
  const id = ruleId(scope, key);
  const now = Date.now();
  const cached = pricingRuleCache.get(id);
  if (cached && cached.expiresAt > now) return cached.value;
  if (pricingRuleCachePrimedUntil > now) return null;
  const doc = await getDocument(`pricing_rules/${id}`);
  const value = doc ? decodeDocument(doc) as Json : null;
  pricingRuleCache.set(id, { value, expiresAt: now + 45_000 });
  return value;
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
    lockUntil: 0, lockReleasedAt: new Date().toISOString(),
  }, state.updateTime || "", ["lockOwner"])]);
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
      const chunk = mapped.slice(offset, offset + MAX_SYNC_BATCH);
      const existingDocs = await getDocuments(chunk.map((item) => "products/" + encodeURIComponent(String(item.sku))));
      const existingBySku = new Map(existingDocs.map((doc) => [documentId(doc), doc]));
      for (const item of chunk) {
        const sku = String(item.sku);
        const oldDoc = existingBySku.get(sku);
        const old = oldDoc ? { id: sku, data: decodeDocument(oldDoc) as Json, updateTime: oldDoc.updateTime || "" } : null;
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
        const activeRule = await resolveStoredRule(next, sku);
        next.legacySellingPrice = activeRule
          ? safeInteger(p.legacySellingPrice) ?? oldSell ?? baseline
          : baseline;
        const memberPrices = await memberPriceMap(next, sku, null, activeRule);
        if (memberPrices) {
          next.memberPrices = memberPrices;
          next.sellingPrice = memberPrices.Silver;
          next.selling_price = memberPrices.Silver;
          next.margin = memberPrices.Silver - (safeInteger(item.cost) ?? 0);
        }
        const fields = Object.fromEntries(Object.entries(next).filter(([, v]) => v !== undefined));
        writes.push(old
          ? updateWrite("products", sku, fields, old.updateTime)
          : createWrite("products", sku, fields));
        const newSellingPrice = safeInteger(next.sellingPrice);
        const oldAvailability = p.providerAvailable === true;
        if (!old || oldCost !== safeInteger(item.cost) || oldAvailability !== (item.providerAvailable === true) ||
            oldSell !== newSellingPrice) {
          writes.push(createWrite("price_history", randomUUID(), {
            sku, action: old ? "DIGIFLAZZ_SYNC" : "PRODUCT_IMPORTED",
            oldCost, newCost: safeInteger(item.cost), oldPrice: oldSell, newPrice: newSellingPrice,
            oldMemberPrices: p.memberPrices || null, newMemberPrices: next.memberPrices || null,
            oldStatus: oldAvailability ? "available" : "unavailable",
            newStatus: item.providerAvailable === true ? "available" : "unavailable",
            actorUid: actor.uid, createdAt: new Date().toISOString(),
          }));
        }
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
    const memberPrices = await memberPriceMap(p, sku, resolved);
    if (!memberPrices) continue;
    const cost = safeInteger(p.cost ?? p.price);
    const disableLossProducts = resolved?.rule.disableLossProducts === true;
    const belowCost = cost !== null && Object.values(memberPrices).some((price) =>
      price < cost || (disableLossProducts && price <= cost));
    items.push({ sku, sellingPrice: memberPrices.Silver, memberPrices,
      providerAvailable: p.providerAvailable !== false, active: p.active !== false && !belowCost,
      priceUnavailableReason: belowCost ? "BELOW_COST" : null });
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
  const prefix = cleanText(data.skuPrefix, 120), cursor = cleanText(data.cursor, 1500);
  const docs = await queryDocuments("products", filters, pageSize + 1, undefined,
    { field: "__name__", direction: "ASCENDING" },
    { ...(prefix && !cursor ? { startAt: prefix } : {}), ...(cursor ? { startAfter: cursor } : {}),
      ...(prefix ? { endAt: prefix + "\uf8ff" } : {}) });
  const page = docs.map((doc) => ({ id: documentId(doc), data: decodeDocument(doc) as Json, updateTime: doc.updateTime || "" }));
  const items: Json[] = [];
  for (const doc of page.slice(0, pageSize)) {
    const p = doc.data, cost = safeInteger(p.cost ?? p.price);
    const memberPrices = await memberPriceMap(p, doc.id);
    const sellingPrice = memberPrices?.Silver ?? safeInteger(p.sellingPrice ?? p.selling_price);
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
async function memberPriceMap(product: Json, sku: string, override: {scope:"sku"|"brand"|"category"|"global";key:string;rule:PricingRule}|null = null, resolvedOverride?: {rule:PricingRule;scope:"sku"|"brand"|"category"|"global";key:string}|null): Promise<Record<string, number> | null> {
  const cost = safeInteger(product.cost ?? product.price);
  if (cost === null || cost < 0) return null;
  const resolved = resolvedOverride === undefined ? await resolveStoredRule(product, sku, override) : resolvedOverride;
  const levels = ["Silver", "Gold", "Platinum", "Diamond"] as const;
  const output: Record<string, number> = {};
  if (resolved) {
    for (const level of levels) {
      const price = calculatePrice(cost, resolved.rule, level);
      if (price === null) return null;
      output[level] = price;
    }
  } else {
    const legacy = safeInteger(product.legacySellingPrice ?? product.sellingPrice ?? product.selling_price ?? product.hargaJual ?? product.harga_jual);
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
    if (!prices || cost === null || Object.values(prices).some((price) => price <= cost)) throw new Error("price_below_cost");
  }
  const before = { active: product.data.active === true };
  const after = { active };
  await commitWrites([
    updateWrite("products", sku, { active, updatedAt: new Date().toISOString() }, product.updateTime, active ? ["priceDisabledReason"] : []),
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
    memberMargins: previous?.memberMargins || {}, startsAtMs: 0, activatedAt: null,
    disableLossProducts: previous?.disableLossProducts === true,
    scope: "sku", key: sku, version, updatedBy: actor.uid, updatedAt: new Date().toISOString(),
  });
  const oldPrices = await memberPriceMap(product.data, sku);
  const oldPrice = oldPrices?.Silver ?? null;
  const nextPrices = await memberPriceMap(product.data, sku, { scope: "sku", key: sku, rule: nextRule });
  const cost = safeInteger(product.data.cost ?? product.data.price);
  if (!nextPrices || cost === null) throw new Error("invalid_result_price");
  const ruleDocumentId = ruleId("sku", sku);
  const ruleDoc = await getDocument(`pricing_rules/${ruleDocumentId}`);
  const historyId = randomUUID(), auditId = randomUUID();
  const writes = [
    ruleDoc ? updateWrite("pricing_rules", ruleDocumentId, nextRule, ruleDoc.updateTime || "") : createWrite("pricing_rules", ruleDocumentId, nextRule),
    updateWrite("products", sku, {
      legacySellingPrice: safeInteger(product.data.legacySellingPrice) ?? (oldPrice ?? nextPrices.Silver),
      sellingPrice: nextPrices.Silver, selling_price: nextPrices.Silver,
      margin: nextPrices.Silver - cost, memberPrices: nextPrices,
      pricingRuleId: ruleDocumentId, pricingRuleVersion: version,
      priceUpdatedAt: new Date().toISOString(), updatedAt: new Date().toISOString(),
    }, product.updateTime),
    createWrite("price_history", historyId, {
      groupId: randomUUID(), sku, action: "MARGIN_RULE_UPDATED", scope: "sku", key: sku,
      ruleId: ruleDocumentId, previousRule: previous, nextRuleVersion: version,
      oldPrice, newPrice: nextPrices.Silver,
      oldMemberPrices: oldPrices, newMemberPrices: nextPrices,
      actorUid: actor.uid, createdAt: new Date().toISOString(),
    }),
    createWrite("audit_logs", auditId, {
      action: "SKU_MARGIN_UPDATED", actorUid: actor.uid, actorRole: actor.role,
      resourcePath: `products/${sku}`, before: { margin: safeInteger(product.data.margin), sellingPrice: oldPrice },
      after: { margin, sellingPrice: nextPrices.Silver }, createdAt: new Date().toISOString(),
    }),
  ];
  await commitWrites(writes);
  invalidatePricingRuleCache();
  return { success: true, oldPrice, newPrice: nextPrices.Silver, memberPrices: nextPrices };
}

async function refreshProductsForScope(scope:string,key:string,actorUid:string):Promise<number>{
  const filters=scope==="category"?[{field:"category",value:key}]:scope==="brand"?[{field:"brand",value:key}]:[];
  const docs=scope==="sku"?[await getDocument(`products/${encodeURIComponent(key)}`)]:await queryDocuments("products",filters,5001);
  if(docs.length>5000) throw new Error("pricing_refresh_exceeds_safe_limit");
  const writes:Json[]=[];
  for(const raw of docs){
    if(!raw) continue;
    const id=documentId(raw),p=decodeDocument(raw) as Json;
    const prices=await memberPriceMap(p,id);
    if(!prices) continue;
    const cost=safeInteger(p.cost??p.price);
    const resolved=await resolveStoredRule(p,id);
    const patch:Json={sellingPrice:prices.Silver,selling_price:prices.Silver,
      margin:prices.Silver-(cost??0),memberPrices:prices,priceUpdatedAt:new Date().toISOString()};
    if(resolved?.rule.disableLossProducts===true&&cost!==null&&Object.values(prices).some(price=>price<=cost)){
      patch.active=false;patch.priceDisabledReason="BELOW_COST";patch.priceDisabledAt=new Date().toISOString();
    }
    const current= safeInteger(p.sellingPrice??p.selling_price);
    if(current!==prices.Silver||JSON.stringify(p.memberPrices||{})!==JSON.stringify(prices)){
      writes.push(updateWrite("products",id,patch,raw.updateTime||""));
      writes.push(createWrite("price_history",randomUUID(),{sku:id,action:"PRICE_REFRESH",oldPrice:current,
        newPrice:prices.Silver,oldMemberPrices:p.memberPrices||null,newMemberPrices:prices,actorUid,createdAt:new Date().toISOString()}));
    }
    if(writes.length>=350){await commitWrites(writes.splice(0,writes.length));}
  }
  if(writes.length) await commitWrites(writes);
  return docs.length;
}
async function rollbackPricing(actor:Actor,data:Json):Promise<Json>{
  const historyId=cleanText(data.historyId,150);
  if(!historyId||historyId.includes("/")) throw new Error("invalid_history_id");
  // Preflight refresh scope before changing the rule so a too-large scope
  // cannot leave the rule rolled back while product prices remain stale.
  const preflightDoc=await getDocument(`price_history/${historyId}`);
  if(!preflightDoc) throw new Error("price_history_not_found");
  const preflight=decodeDocument(preflightDoc) as Json;
  const preflightScope=cleanText(preflight.scope,20),preflightKey=cleanText(preflight.key,120);
  if(preflightScope==="global"||preflightScope==="category"||preflightScope==="brand"){
    const filters=preflightScope==="category"?[{field:"category",value:preflightKey}]:
      preflightScope==="brand"?[{field:"brand",value:preflightKey}]:[];
    const affected=await queryDocuments("products",filters,5001);
    if(affected.length>5000) throw new Error("pricing_refresh_exceeds_safe_limit");
  }
  const tx=await beginTransaction();
  try{
    const historyDoc=await getDocument(`price_history/${historyId}`,tx);
    if(!historyDoc) throw new Error("price_history_not_found");
    const history=decodeDocument(historyDoc) as Json;
    const id=cleanText(history.ruleId,150);
    if(!id) throw new Error("rollback_history_missing_rule");
    const ruleDoc=await getDocument(`pricing_rules/${id}`,tx);
    const current=ruleDoc?decodeDocument(ruleDoc) as Json:null;
    if(!current||current.version!==history.nextRuleVersion) throw new Error("rollback_version_conflict");
    const rollbackId=randomUUID(),now=new Date().toISOString();
    const writes:Json[]=[];
    if(history.previousRule&&typeof history.previousRule==="object"){
      const previous={...(history.previousRule as Json),version:(safeInteger(current.version)??0)+1,
        rolledBackAt:now,rolledBackBy:actor.uid};
      writes.push(updateWrite("pricing_rules",id,previous,ruleDoc?.updateTime||""));
    }else if(ruleDoc){
      writes.push(deleteWrite("pricing_rules",id,ruleDoc.updateTime||""));
    }
    writes.push(createWrite("price_history",rollbackId,{groupId:history.groupId||null,sku:history.sku||null,
      scope:history.scope||null,ruleId:id,action:"ROLLBACK",reversesHistoryId:historyId,
      previousRule:current,actorUid:actor.uid,createdAt:now}));
    writes.push(createWrite("audit_logs",randomUUID(),{action:"PRICING_RULE_ROLLBACK",actorUid:actor.uid,
      actorRole:actor.role,resourcePath:`pricing_rules/${id}`,before:current,after:history.previousRule||null,
      reversesHistoryId:historyId,createdAt:now}));
    await commitTransaction(tx,writes);
    invalidatePricingRuleCache();
    await refreshProductsForScope(cleanText(history.scope,20),cleanText(history.key,120),actor.uid);
    return {success:true,rollbackHistoryId:rollbackId};
  }catch(error){
    await rollbackTransaction(tx).catch(()=>{});
    throw error;
  }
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


async function previewPricing(data: Json): Promise<Json> {
  const scope=cleanText(data.scope,20), key=cleanText(data.key,120);
  if(!["global","category","brand","sku","selection"].includes(scope)||(!["global","selection"].includes(scope)&&!key)||key.includes("/")) throw new Error("invalid_pricing_scope");
  const rule=normalizeRule(data.rule||{});
  const skus=Array.isArray(data.skus)?[...new Set(data.skus.map(v=>cleanText(v,120)).filter(v=>v&&!v.includes("/")))]:[];
  if(scope==="selection"&&(!skus.length||skus.length>150)) throw new Error("invalid_selection_size");
  let docs: Array<{id:string;data:Json}>=[];
  let statsDocs: Array<{id:string;data:Json}> = [];
  let sampleOnly=false, affectedCount=0;
  if(scope==="selection"||skus.length){
    if(skus.length>150) throw new Error("invalid_preview_sku_count");
    for(const sku of skus){const p=await readProduct(sku);if(p)docs.push({id:sku,data:p.data});}
    affectedCount=docs.length;
  }else if(scope==="sku"){
    const p=await readProduct(key);if(p)docs=[{id:key,data:p.data}];affectedCount=docs.length;
  }else{
    const filters=scope==="category"?[{field:"category",value:key}]:scope==="brand"?[{field:"brand",value:key}]:[];
    const all=await queryDocuments("products",filters,5001);
    if(all.length>5000) throw new Error("pricing_scope_exceeds_safe_limit");
    affectedCount=all.length;sampleOnly=all.length>150;
    statsDocs=all.map(doc=>({id:documentId(doc),data:decodeDocument(doc) as Json}));
    docs=statsDocs.slice(0,150);
  }
  const items:Json[]=[];
  const statChanges:number[]=[];
  for(const doc of docs){
    const cost=safeInteger(doc.data.cost??doc.data.price);
    const oldPrices=await memberPriceMap(doc.data,doc.id);
    const oldPrice=oldPrices?.Silver??null;
    const overrideScope=scope==="selection"?"sku":scope as "sku"|"brand"|"category"|"global";
    const overrideKey=scope==="selection"?doc.id:key;
    const next=await memberPriceMap(doc.data,doc.id,{scope:overrideScope,key:overrideKey,rule});
    if(!next){items.push({sku:doc.id,name:cleanText(doc.data.product_name||doc.data.name,200),cost,oldPrice,newPrice:null,warning:"Harga baru tidak valid atau tidak aman."});continue;}
    const newPrice=next.Silver, margin=newPrice-(cost??0), warnings:string[]=[];
    if(Object.values(next).some(v=>v<=(cost??0))) warnings.push("Ada level member dengan harga tidak melebihi modal.");
    if(margin<(safeInteger(data.minimumMargin)??0)) warnings.push("Margin di bawah batas minimum.");
    if(doc.data.providerAvailable!==true) warnings.push("SKU sedang gangguan dari provider.");
    if(oldPrice!==null&&oldPrice>0) statChanges.push(Math.abs((newPrice-oldPrice)/oldPrice)*100);
    items.push({sku:doc.id,name:cleanText(doc.data.product_name||doc.data.productName||doc.data.name,200),cost,
      oldPrice,newPrice,margin,memberPrices:next,warning:warnings.join(" ")});
  }
  const previous=scope==="selection"?null:await readRule(scope,key);
  if(sampleOnly){
    statChanges.length=0;
    for(const doc of statsDocs){
      const oldPrices=await memberPriceMap(doc.data,doc.id); const oldPrice=oldPrices?.Silver??null;
      const overrideScope=scope as "category"|"brand"|"global";
      const next=await memberPriceMap(doc.data,doc.id,{scope:overrideScope,key,rule});
      if(oldPrice!==null&&oldPrice>0&&next) statChanges.push(Math.abs((next.Silver-oldPrice)/oldPrice)*100);
    }
  }
  const averageChangePercent=statChanges.length?statChanges.reduce((a,b)=>a+b,0)/statChanges.length:0;
  return {scope,key,count:items.length,affectedCount,averageChangePercent,largePriceChange:averageChangePercent>30,
    sampleOnly,items,previousRule:previous,hasWarnings:items.some(i=>!!i.warning)||averageChangePercent>30};
}
async function applyPricing(actor:Actor,data:Json):Promise<Json>{
  if(data.confirmed!==true) throw new Error("preview_confirmation_required");
  const scope=cleanText(data.scope,20),key=cleanText(data.key,120);
  if(!["global","category","brand","sku","selection"].includes(scope)||(!["global","selection"].includes(scope)&&!key)||key.includes("/")) throw new Error("invalid_pricing_scope");
  const rule=normalizeRule(data.rule||{});
  const skus=Array.isArray(data.skus)?[...new Set(data.skus.map(v=>cleanText(v,120)).filter(v=>v&&!v.includes("/")))]:[];
  if(!skus.length||skus.length>150) throw new Error("invalid_apply_sku_list");
  let targets:Array<{id:string;data:Json;updateTime:string}>=[];
  let affectedCount=skus.length;
  if(scope==="selection"){
    for(const sku of skus){const p=await readProduct(sku);if(p)targets.push(p);}
  }else if(scope==="sku"){
    const p=await readProduct(key);if(p)targets=[p];affectedCount=targets.length;
  }else{
    const filters=scope==="category"?[{field:"category",value:key}]:scope==="brand"?[{field:"brand",value:key}]:[];
    const docs=await queryDocuments("products",filters,5001);
    if(docs.length>5000) throw new Error("pricing_scope_exceeds_safe_limit");
    targets=docs.map(doc=>({id:documentId(doc),data:decodeDocument(doc) as Json,updateTime:doc.updateTime||""}));
    affectedCount=targets.length;
  }
  if(!targets.length) throw new Error("no_matching_products");
  if((scope==="global"||affectedCount>150)&&safeInteger(data.confirmAffectedCount)!==affectedCount) throw new Error("affected_count_confirmation_mismatch");
  if(scope!=="selection"&&scope!=="sku"&&targets.length!==affectedCount) throw new Error("pricing_scope_changed_retry");
  const changes:number[]=[];
  for(const p of targets){
    const oldPrices=await memberPriceMap(p.data,p.id); const oldPrice=oldPrices?.Silver??null;
    const overrideScope=scope==="selection"?"sku":scope as "sku"|"brand"|"category"|"global";
    const overrideKey=scope==="selection"?p.id:key;
    const next=await memberPriceMap(p.data,p.id,{scope:overrideScope,key:overrideKey,rule});
    if(!next) throw new Error("invalid_result_price");
    if(oldPrice!==null&&oldPrice>0) changes.push(Math.abs((next.Silver-oldPrice)/oldPrice)*100);
  }
  const average=changes.length?changes.reduce((a,b)=>a+b,0)/changes.length:0;
  if(average>30&&data.allowLargePriceChange!==true) throw new Error("large_price_change_confirmation_required");
  const groupId=randomUUID(), now=new Date().toISOString();
  let updated=0;
  if(scope==="selection"){
    const writes:Json[]=[];
    for(const p of targets){
      const ruleKey=p.id,docId=ruleId("sku",ruleKey),oldRule=await readRule("sku",ruleKey);
      const version=(safeInteger(oldRule?.version)??0)+1;
      const nextRule={...rule,...((rule.startsAtMs ?? 0)>Date.now()&&oldRule?{fallbackRule:oldRule}:{}),scope:"sku",key:ruleKey,version,
        activatedAt:null,disableLossProducts:data.disableLossProducts===true,updatedBy:actor.uid,updatedAt:now};
      const oldPrices=await memberPriceMap(p.data,p.id); const oldPrice=oldPrices?.Silver??null;
      const oldMemberPrices=oldPrices;
      const prices=await memberPriceMap(p.data,p.id,{scope:"sku",key:ruleKey,rule:nextRule as PricingRule});
      if(!prices) throw new Error("invalid_result_price");
      const ruleDoc=await getDocument(`pricing_rules/${docId}`);
      writes.push(ruleDoc?updateWrite("pricing_rules",docId,nextRule,ruleDoc.updateTime||""):createWrite("pricing_rules",docId,nextRule));
      writes.push(createWrite("price_history",randomUUID(),{groupId,sku:p.id,scope:"sku",key:p.id,ruleId:docId,previousRule:oldRule,
        nextRuleVersion:version,oldPrice,newPrice:prices.Silver,oldMemberPrices,newMemberPrices:prices,
        action:"MARGIN_RULE_UPDATED",actorUid:actor.uid,createdAt:now}));
      if((rule.startsAtMs ?? 0)<=Date.now()) writes.push(updateWrite("products",p.id,{legacySellingPrice:safeInteger(p.data.legacySellingPrice)??oldPrice??prices.Silver,
        sellingPrice:prices.Silver,selling_price:prices.Silver,margin:prices.Silver-(safeInteger(p.data.cost??p.data.price)??0),
        memberPrices:prices,pricingRuleId:docId,pricingRuleVersion:version,priceUpdatedAt:now,
        ...(data.disableLossProducts===true&&Object.values(prices).some(price=>price<=(safeInteger(p.data.cost??p.data.price)??0))
          ?{active:false,priceDisabledReason:"BELOW_COST",priceDisabledAt:now}: {})},p.updateTime));
      updated++;
    }
    writes.push(createWrite("audit_logs",randomUUID(),{action:"PRICING_BULK_SKU_UPDATED",actorUid:actor.uid,actorRole:actor.role,
      resourcePath:"pricing_rules",groupId,skuCount:updated,createdAt:now}));
    await commitWrites(writes);
  }else{
    const docId=ruleId(scope,key),previous=await readRule(scope,key),version=(safeInteger(previous?.version)??0)+1;
    const nextRule={...rule,...((rule.startsAtMs ?? 0)>Date.now()&&previous?{fallbackRule:previous}:{}),scope,key,version,activatedAt:null,
      disableLossProducts:data.disableLossProducts===true,updatedBy:actor.uid,updatedAt:now};
    const ruleDoc=await getDocument(`pricing_rules/${docId}`);
    for(let offset=0;offset<targets.length;offset+=150){
      const writes:Json[]=[];
      if(offset===0) writes.push(ruleDoc?updateWrite("pricing_rules",docId,nextRule,ruleDoc.updateTime||""):createWrite("pricing_rules",docId,nextRule));
      for(const p of targets.slice(offset,offset+150)){
        const oldPrices=await memberPriceMap(p.data,p.id); const oldPrice=oldPrices?.Silver??null;
        const oldMemberPrices=p.data.memberPrices||null;
        const prices=await memberPriceMap(p.data,p.id,{scope:scope as "sku"|"brand"|"category"|"global",key,rule:nextRule as PricingRule});
        if(!prices) throw new Error("invalid_result_price");
        writes.push(createWrite("price_history",randomUUID(),{groupId,sku:p.id,scope,key,ruleId:docId,previousRule:previous,
          nextRuleVersion:version,oldPrice,newPrice:prices.Silver,oldMemberPrices,newMemberPrices:prices,
          action:"MARGIN_RULE_UPDATED",actorUid:actor.uid,createdAt:now}));
        if((rule.startsAtMs ?? 0)<=Date.now()) writes.push(updateWrite("products",p.id,{legacySellingPrice:safeInteger(p.data.legacySellingPrice)??oldPrice??prices.Silver,
          sellingPrice:prices.Silver,selling_price:prices.Silver,margin:prices.Silver-(safeInteger(p.data.cost??p.data.price)??0),
          memberPrices:prices,pricingRuleId:docId,pricingRuleVersion:version,priceUpdatedAt:now,
          ...(data.disableLossProducts===true&&Object.values(prices).some(price=>price<=(safeInteger(p.data.cost??p.data.price)??0))
            ?{active:false,priceDisabledReason:"BELOW_COST",priceDisabledAt:now}: {})},p.updateTime));
      }
      if(offset+150>=targets.length) writes.push(createWrite("audit_logs",randomUUID(),{action:"PRICING_RULE_UPDATED",actorUid:actor.uid,
        actorRole:actor.role,resourcePath:`pricing_rules/${docId}`,before:previous,after:nextRule,groupId,skuCount:targets.length,createdAt:now}));
      await commitWrites(writes);
      updated+=Math.min(150,targets.length-offset);
    }
  }
  invalidatePricingRuleCache();
  return {success:true,groupId,updated,ruleVersion:scope==="selection"?null:(safeInteger((await readRule(scope,key))?.version)??null)};
}
async function previewProductImport(data:Json):Promise<Json>{
  const raw=Array.isArray(data.items)?data.items:[];
  const normalized=normalizeImportItems(raw);
  const items:Json[]=[];
  for(const item of normalized){
    const p=await readProduct(item.sku);if(!p) throw new Error(`product_not_found_${item.sku}`);
    const old=await memberPriceMap(p.data,item.sku);
    const next=item.margin===null?old:await memberPriceMap(p.data,item.sku,
      {scope:"sku",key:item.sku,rule:normalizeRule({mode:"fixed",value:item.margin,rounding:0})});
    const newPrice=next?.Silver??null;
    if(item.promoPrice!==null&&(newPrice===null||item.promoPrice<=newPrice)) throw new Error(`invalid_promo_price_${item.sku}`);
    const warning:string[]=[];
    if(newPrice!==null&&newPrice<=(safeInteger(p.data.cost??p.data.price)??0)) warning.push("Harga jual tidak melebihi modal.");
    if(p.data.providerAvailable!==true) warning.push("SKU sedang gangguan dari provider.");
    items.push({sku:item.sku,margin:item.margin,oldPrice:old?.Silver??null,newPrice,warning:warning.join(" ")});
  }
  return {items,count:items.length,hasWarnings:items.some(i=>!!i.warning)};
}
async function applyProductImport(actor:Actor,data:Json):Promise<Json>{
  if(data.confirmed!==true) throw new Error("import_confirmation_required");
  const normalized=normalizeImportItems(Array.isArray(data.items)?data.items:[]);
  const groupId=randomUUID(),now=new Date().toISOString(),writes:Json[]=[];
  for(const item of normalized){
    const p=await readProduct(item.sku);if(!p) throw new Error(`product_not_found_${item.sku}`);
    const oldPrices=await memberPriceMap(p.data,item.sku); const oldPrice=oldPrices?.Silver??null;
    let prices=await memberPriceMap(p.data,item.sku);
    let nextRuleId:string|null=null,previousRule:Json|null=null,nextVersion:number|null=null;
    if(item.margin!==null){
      previousRule=await readRule("sku",item.sku);nextVersion=(safeInteger(previousRule?.version)??0)+1;
      const nextRule=normalizeRule({mode:"fixed",value:item.margin,rounding:0,memberMargins:{},startsAtMs:0,
        activatedAt:null,scope:"sku",key:item.sku,version:nextVersion,updatedBy:actor.uid,updatedAt:now});
      prices=await memberPriceMap(p.data,item.sku,{scope:"sku",key:item.sku,rule:nextRule});
      const cost=safeInteger(p.data.cost??p.data.price);
      if(!prices||cost===null||prices.Silver<=cost) throw new Error(`margin_not_above_cost_${item.sku}`);
      nextRuleId=ruleId("sku",item.sku);
      const existing=await getDocument(`pricing_rules/${nextRuleId}`);
      writes.push(existing?updateWrite("pricing_rules",nextRuleId,nextRule,existing.updateTime||""):createWrite("pricing_rules",nextRuleId,nextRule));
    }
    const newPrice=prices?.Silver??oldPrice;
    if(item.promoPrice!==null&&(!newPrice||item.promoPrice<=newPrice)) throw new Error(`invalid_promo_price_${item.sku}`);
    const patch:Json={priceLabel:item.label,displayOrder:item.displayOrder,promoPrice:item.promoPrice,updatedAt:now};
    if(item.margin!==null&&prices){
      patch.legacySellingPrice=safeInteger(p.data.legacySellingPrice)??oldPrice??newPrice;
      patch.sellingPrice=prices.Silver;patch.selling_price=prices.Silver;patch.margin=prices.Silver-(safeInteger(p.data.cost??p.data.price)??0);
      patch.memberPrices=prices;patch.pricingRuleId=nextRuleId;patch.pricingRuleVersion=nextVersion;patch.priceUpdatedAt=now;
    }
    writes.push(updateWrite("products",item.sku,patch,p.updateTime));
    writes.push(createWrite("price_history",randomUUID(),{groupId,sku:item.sku,action:item.margin!==null?"MARGIN_RULE_UPDATED":"DISPLAY_IMPORTED",
      scope:item.margin!==null?"sku":null,key:item.margin!==null?item.sku:null,ruleId:nextRuleId,previousRule,nextRuleVersion:nextVersion,
      oldPrice,newPrice,oldMemberPrices:oldPrices,actorUid:actor.uid,createdAt:now}));
  }
  writes.push(createWrite("audit_logs",randomUUID(),{action:"PRODUCT_CATALOG_EXCEL_IMPORT",actorUid:actor.uid,actorRole:actor.role,
    resourcePath:"products",groupId,skuCount:normalized.length,createdAt:now}));
  if(writes.length>500) throw new Error("import_write_limit_exceeded");
  await commitWrites(writes);
  invalidatePricingRuleCache();
  return {success:true,imported:normalized.length,groupId};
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
  let actor: Actor | null = null;
  if (action !== "catalog_prices") {
    try {
      actor = await financeActor(session);
    } catch {
      return fail("admin_claim_verification_unavailable", 503);
    }
  }
  try {
    if (actor) await writeAdminAudit({ actorUid: actor.uid, actorRole: actor.role, action, resourceType: "pricing", metadata: data, request });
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
    if (action === "set_product_active" || action === "update_product_display" || action === "set_sku_margin" || action === "list_price_history" ||
        action === "preview_pricing" || action === "apply_pricing" || action === "rollback_pricing" || action === "preview_product_import" || action === "apply_product_import") {
      if (!actor) return fail("forbidden", 403);
      if (action === "set_product_active") return json(await setProductActive(actor, data));
      if (action === "update_product_display") return json(await updateProductDisplay(actor, data));
      if (action === "set_sku_margin") return json(await setSkuMargin(actor, data));
      if (action === "list_price_history") return json(await listPriceHistory(data));
      if (action === "preview_pricing") return json(await previewPricing(data));
      if (action === "apply_pricing") return json(await applyPricing(actor, data));
      if (action === "rollback_pricing") return json(await rollbackPricing(actor, data));
      if (action === "preview_product_import") return json(await previewProductImport(data));
      return json(await applyProductImport(actor, data));
    }
    return fail("pricing_action_not_implemented", 501);
  } catch (error) {
    const message = error instanceof Error ? error.message : "pricing_request_failed";
    const status = message.includes("not_found") ? 404 : message.includes("forbidden") ? 403 : 400;
    return fail(message, status);
  }
});
