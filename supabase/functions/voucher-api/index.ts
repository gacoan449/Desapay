import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import {
  beginTransaction, rollbackTransaction, getDocument, queryDocuments,
  decodeDocument, documentId, updateWrite, createWrite, commitTransaction,
  listDocuments, commitWrites, deleteWrite,
} from "../_shared/firestore_rest.ts";
import { normalizeVoucherCode, validateVoucher, publicVoucher } from "../_shared/voucher_engine.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";
const CORS = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
  "content-type": "application/json",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers:CORS});
const clean = (v: unknown, max=120) => typeof v === "string" ? v.trim().slice(0,max) : "";
const sha = async (value: string) => {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map(x=>x.toString(16).padStart(2,"0")).join("");
};
const jakartaDay = (ms: number) => new Intl.DateTimeFormat("en-CA", {
  timeZone:"Asia/Jakarta",year:"numeric",month:"2-digit",day:"2-digit",
}).format(new Date(ms));
const serverTimestamp = () => new Date().toISOString();
const marketingAllowed = (claims: Record<string, unknown>) => {
  if (!["marketing","super_admin"].includes(String(claims.adminRole || ""))) return false;
  if (claims.adminRole === "super_admin") {
    const firebase = claims.firebase && typeof claims.firebase === "object" ? claims.firebase as Record<string,unknown> : {};
    if (firebase.sign_in_second_factor !== "totp") return false;
  }
  return true;
};
function requireMarketing(claims: Record<string, unknown>) {
  if (!marketingAllowed(claims)) throw Object.assign(new Error("forbidden"),{status:403});
}
async function get(path: string, tx?: string) {
  const doc = await getDocument(path,tx);
  return doc ? {doc,data:decodeDocument(doc)} : null;
}
async function audit(actor: string, role: string, action: string, resourceId: string, before: unknown, after: unknown) {
  const id = crypto.randomUUID().replaceAll("-","");
  await commitWrites([createWrite("audit_logs",id,{
    action,actorUid:actor,actorRole:role,resourceId,before,after,createdAt:serverTimestamp(),
  })]);
}
async function adminUpsert(data: any, uid: string, role: string) {
  requireMarketing({adminRole:role});
  const input=data?.voucher;
  if(!input || typeof input!=="object" || Array.isArray(input)) throw Object.assign(new Error("invalid_argument"),{status:400});
  const voucher=validateVoucher(input);
  const title=clean(input.title,120);
  if(!title) throw Object.assign(new Error("voucher_title_required"),{status:400});
  const status=["DRAFT","SCHEDULED","ACTIVE","PAUSED","COMPLETED","ARCHIVED"].includes(String(voucher.status))?String(voucher.status):"DRAFT";
  const tx=await beginTransaction();
  try {
    const existing=await get("vouchers/"+voucher.code,tx);
    const previous=existing?.data||{};
    const claimedCount=Number.isSafeInteger(previous.claimedCount)?previous.claimedCount:0;
    const usedCount=Number.isSafeInteger(previous.usedCount)?previous.usedCount:0;
    const reservedCount=Number.isSafeInteger(previous.reservedCount)?previous.reservedCount:0;
    const reservedBudget=Number.isSafeInteger(previous.reservedBudget)?previous.reservedBudget:0;
    const spent=(Number.isSafeInteger(previous.discountIssued)?previous.discountIssued:0)+(Number.isSafeInteger(previous.cashbackIssued)?previous.cashbackIssued:0);
    if(Number(voucher.budget)>0 && Number(voucher.budget)<spent+reservedBudget) throw Object.assign(new Error("budget_below_spent_and_reserved"),{status:409});
    if(Number(voucher.totalQuota)<usedCount+reservedCount) throw Object.assign(new Error("quota_below_used_and_reserved"),{status:409});
    const effective=usedCount>=Number(voucher.totalQuota)?"EXHAUSTED":status;
    const now=serverTimestamp();
    const value={...voucher,title,description:clean(input.description,500),status:effective,isActive:effective==="ACTIVE",
      claimedCount,usedCount,reservedCount,reservedBudget,redeemedCount:Number.isSafeInteger(previous.redeemedCount)?previous.redeemedCount:0,
      createdAt:previous.createdAt||now,createdBy:previous.createdBy||uid,updatedAt:now,updatedBy:uid};
    const writes=existing
      ? [updateWrite("vouchers",voucher.code,value,existing.doc.updateTime!)]
      : [createWrite("vouchers",voucher.code,value)];
    writes.push(createWrite("audit_logs",crypto.randomUUID().replaceAll("-",""),{
      action:existing?"VOUCHER_UPDATED":"VOUCHER_CREATED",actorUid:uid,actorRole:role,resourceId:voucher.code,
      before:existing?{status:previous.status,totalQuota:previous.totalQuota}:null,
      after:{status,totalQuota:voucher.totalQuota,discountType:voucher.discountType},createdAt:now,
    }));
    await commitTransaction(tx,writes as any[]);
    return {success:true,code:voucher.code,status};
  } catch(e) { await rollbackTransaction(tx).catch(()=>{}); throw e; }
}
async function generateCodes(data:any,uid:string,role:string) {
  requireMarketing({adminRole:role});
  const template=data?.template,prefix=clean(data?.prefix,10).toUpperCase(),count=Number(data?.count);
  if(!/^[A-Z0-9]{2,10}$/.test(prefix)||!Number.isSafeInteger(count)||count<1||count>200||!template||typeof template!=="object"||Array.isArray(template))
    throw Object.assign(new Error("invalid_generation_input"),{status:400});
  const title=clean(template.title,120);
  if(!title) throw Object.assign(new Error("voucher_title_required"),{status:400});
  const status=["DRAFT","SCHEDULED","ACTIVE"].includes(String(template.status||"DRAFT").toUpperCase())?String(template.status||"DRAFT").toUpperCase():"DRAFT";
  const docs:any[]=[]; const codes=new Set<string>(); let attempts=0;
  while(docs.length<count && attempts<count*30) {
    attempts++;
    const random=new Uint8Array(4); crypto.getRandomValues(random);
    const code=prefix+[...random].map(x=>x.toString(16).padStart(2,"0")).join("").toUpperCase();
    if(codes.has(code)) continue;
    const normalized=validateVoucher({...template,code,title,status});
    const exists=await get("vouchers/"+code);
    if(exists) continue;
    codes.add(code);
    docs.push({code,normalized});
  }
  if(docs.length!==count) throw Object.assign(new Error("voucher_code_generation_conflict"),{status:409});
  const now=serverTimestamp();
  const writes=docs.map(({code,normalized})=>createWrite("vouchers",code,{
    ...normalized,title,description:clean(template.description,500),status,isActive:status==="ACTIVE",
    claimedCount:0,usedCount:0,reservedCount:0,reservedBudget:0,redeemedCount:0,cashbackIssued:0,discountIssued:0,
    createdBy:uid,updatedBy:uid,createdAt:now,updatedAt:now,
  }));
  writes.push(createWrite("audit_logs",crypto.randomUUID().replaceAll("-",""),{
    action:"VOUCHER_CODES_GENERATED",actorUid:uid,actorRole:role,resourceId:prefix,after:{prefix,count,status},createdAt:now,
  }));
  await commitWrites(writes as any[]);
  return {success:true,prefix,count:docs.length,codes:docs.map(x=>x.code)};
}
async function listVouchers(role:string) {
  requireMarketing({adminRole:role});
  const docs=await listDocuments("vouchers",500);
  const items=docs.map(doc=>({code:documentId(doc),data:decodeDocument(doc)}))
    .sort((a,b)=>String(b.data.updatedAt||"").localeCompare(String(a.data.updatedAt||"")))
    .map(x=>publicVoucher(x.code,x.data));
  return {items};
}
async function reportVouchers(role:string) {
  requireMarketing({adminRole:role});
  const docs=await listDocuments("vouchers",500);
  const report:any={vouchers:0,claimed:0,redeemed:0,cashbackIssued:0,discountIssued:0,budget:0,budgetRemaining:0,budgetOverrun:0,unlimitedBudgetVouchers:0,reservedBudget:0};
  for(const doc of docs) {
    const d=decodeDocument(doc); report.vouchers++;
    report.claimed+=Number.isSafeInteger(d.claimedCount)?d.claimedCount:0;
    report.redeemed+=Number.isSafeInteger(d.redeemedCount)?d.redeemedCount:0;
    report.cashbackIssued+=Number.isSafeInteger(d.cashbackIssued)?d.cashbackIssued:0;
    report.discountIssued+=Number.isSafeInteger(d.discountIssued)?d.discountIssued:0;
    const budget=Number.isSafeInteger(d.budget)?d.budget:0,reserved=Number.isSafeInteger(d.reservedBudget)?d.reservedBudget:0;
    const spent=(Number.isSafeInteger(d.discountIssued)?d.discountIssued:0)+(Number.isSafeInteger(d.cashbackIssued)?d.cashbackIssued:0);
    if(budget>0){report.budget+=budget;report.budgetRemaining+=Math.max(0,budget-spent-reserved);report.budgetOverrun+=Math.max(0,spent+reserved-budget);}
    else report.unlimitedBudgetVouchers++;
    report.reservedBudget+=reserved;
  }
  report.totalPromoCost=report.cashbackIssued+report.discountIssued;report.budgetReserved=report.reservedBudget;
  return report;
}
async function claim(data:any,uid:string,emailVerified:boolean) {
  if(!emailVerified) throw Object.assign(new Error("email_verification_required"),{status:412});
  const code=normalizeVoucherCode(data?.code);
  const deviceKey=clean(data?.deviceKey,64).toLowerCase();
  if(!/^[a-f0-9]{64}$/.test(deviceKey)) throw Object.assign(new Error("invalid_installation_identity"),{status:400});
  const dayKey=jakartaDay(Date.now());
  const [limitId,deviceLimitId]=await Promise.all([sha(uid+"\n"+dayKey),sha(deviceKey+"\n"+dayKey)]);
  // Rate counters are incremented atomically before checking the voucher, matching the anti-enumeration limit.
  const rateTx=await beginTransaction();
  try {
    const [l,d]=await Promise.all([get("voucher_claim_limits/"+limitId,rateTx),get("voucher_device_claim_limits/"+deviceLimitId,rateTx)]);
    const attempts=Number.isSafeInteger(l?.data.attempts)?l!.data.attempts:0;
    const deviceAttempts=Number.isSafeInteger(d?.data.attempts)?d!.data.attempts:0;
    if(attempts>=30) throw Object.assign(new Error("daily_account_claim_attempt_limit"),{status:429});
    if(deviceAttempts>=20) throw Object.assign(new Error("daily_device_claim_attempt_limit"),{status:429});
    const now=serverTimestamp();
    const writes:any[]=[];
    writes.push(l?updateWrite("voucher_claim_limits",limitId,{uid,dayKey,attempts:attempts+1,updatedAt:now},l.doc.updateTime!):createWrite("voucher_claim_limits",limitId,{uid,dayKey,attempts:1,updatedAt:now}));
    writes.push(d?updateWrite("voucher_device_claim_limits",deviceLimitId,{deviceHash:deviceLimitId,dayKey,attempts:deviceAttempts+1,updatedAt:now},d.doc.updateTime!):createWrite("voucher_device_claim_limits",deviceLimitId,{deviceHash:deviceLimitId,dayKey,attempts:1,updatedAt:now}));
    await commitTransaction(rateTx,writes);
  } catch(e) {await rollbackTransaction(rateTx).catch(()=>{});throw e;}
  const tx=await beginTransaction();
  try {
    const [voucher,user,claims]=await Promise.all([
      get("vouchers/"+code,tx),get("users/"+uid,tx),
      queryDocuments("voucher_claims",[{field:"uid",value:uid},{field:"voucherCode",value:code}],100,tx),
    ]);
    if(!voucher||!user) throw Object.assign(new Error("voucher_or_user_not_found"),{status:404});
    const claimRows=claims.map(doc=>({doc,id:documentId(doc),data:decodeDocument(doc)}));
    const reusable=claimRows.find(x=>["CLAIMED","RESERVED"].includes(String(x.data.status||"")));
    if(reusable){await rollbackTransaction(tx);return {success:true,reused:true,claimId:reusable.id,status:reusable.data.status};}
    const v=voucher.data, nowMs=Date.now();
    const starts=Number.isSafeInteger(v.startsAtMs)?v.startsAtMs:0,ends=Number.isSafeInteger(v.endsAtMs)?v.endsAtMs:0;
    const claimed=Number.isSafeInteger(v.claimedCount)?v.claimedCount:0,used=Number.isSafeInteger(v.usedCount)?v.usedCount:0;
    const total=Number.isSafeInteger(v.totalQuota)?v.totalQuota:0,perUser=Number.isSafeInteger(v.perUserQuota)?v.perUserQuota:1;
    const consumed=claimRows.filter(x=>["CLAIMED","RESERVED","REDEEMED"].includes(String(x.data.status||""))).length;
    if(consumed>=perUser) throw Object.assign(new Error("per_user_quota_reached"),{status:409});
    if(v.isActive!==true||v.status!=="ACTIVE"||(starts&&nowMs<starts)||(ends&&nowMs>=ends)||total<1||used>=total)
      throw Object.assign(new Error("voucher_inactive_or_quota_exhausted"),{status:409});
    if(user.data.role!=="user"||user.data.disabled===true||user.data.isBlocked===true)
      throw Object.assign(new Error("account_not_eligible"),{status:403});
    const claimId=await sha(code+"\n"+uid+"\n"+claimRows.length);
    const now=serverTimestamp();
    await commitTransaction(tx,[
      updateWrite("vouchers",code,{claimedCount:claimed+1,updatedAt:now},voucher.doc.updateTime!),
      createWrite("voucher_claims",claimId,{claimId,voucherCode:code,uid,status:"CLAIMED",claimedAt:now,updatedAt:now}),
    ]);
    return {success:true,claimId,status:"CLAIMED"};
  } catch(e) {await rollbackTransaction(tx).catch(()=>{});throw e;}
}
async function listMine(uid:string) {
  const claims=await queryDocuments("voucher_claims",[{field:"uid",value:uid}],100);
  const rows=claims.map(doc=>({doc,id:documentId(doc),data:decodeDocument(doc)}));
  rows.sort((a,b)=>String(b.data.claimedAt||"").localeCompare(String(a.data.claimedAt||"")));
  const items=[];
  for(const row of rows) {
    const code=String(row.data.voucherCode||""); if(!code) continue;
    const voucher=await get("vouchers/"+code); if(!voucher) continue;
    const claimedAt=row.data.claimedAt?Date.parse(String(row.data.claimedAt)):NaN;
    items.push({claimId:row.id,status:row.data.status||"CLAIMED",claimedAtMs:Number.isFinite(claimedAt)?claimedAt:null,voucher:publicVoucher(code,voucher.data)});
  }
  return {items};
}
async function refreshLifecycle() {
  const expected=Deno.env.get("VOUCHER_LIFECYCLE_SECRET")||"";
  if(!expected) throw Object.assign(new Error("lifecycle_secret_not_configured"),{status:503});
  const supplied=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
  // Internal scheduled invocation must use the dedicated secret; no user JWT is accepted for this action.
  if(!supplied) throw Object.assign(new Error("service_role_not_configured"),{status:503});
  const now=Date.now(),docs=await listDocuments("vouchers",500),writes:any[]=[],completed:string[]=[];
  for(const doc of docs) {
    const v=decodeDocument(doc),status=String(v.status||"DRAFT").toUpperCase();
    const starts=Number.isSafeInteger(v.startsAtMs)?v.startsAtMs:0,ends=Number.isSafeInteger(v.endsAtMs)?v.endsAtMs:0;
    const used=Number.isSafeInteger(v.usedCount)?v.usedCount:0,quota=Number.isSafeInteger(v.totalQuota)?v.totalQuota:0;
    let next=status;
    if(["ACTIVE","SCHEDULED"].includes(status)&&ends&&now>=ends) next="COMPLETED";
    else if(["ACTIVE","SCHEDULED","EXHAUSTED"].includes(status)&&quota>0&&used>=quota) next="EXHAUSTED";
    else if(status==="EXHAUSTED"&&quota>used&&(!ends||now<ends)) next="ACTIVE";
    else if(status==="SCHEDULED"&&(!starts||now>=starts)) next="ACTIVE";
    if(next==="COMPLETED"&&status!=="COMPLETED") completed.push(documentId(doc));
    if(next!==status||(v.isActive===true)!==(next==="ACTIVE"))
      writes.push(updateWrite("vouchers",documentId(doc),{status:next,isActive:next==="ACTIVE",lifecycleUpdatedAt:serverTimestamp()},doc.updateTime!));
  }
  if(writes.length) await commitWrites(writes);
  for(const code of completed) {
    const claims=await queryDocuments("voucher_claims",[{field:"voucherCode",value:code}],500);
    const expire=claims.filter(doc=>decodeDocument(doc).status==="CLAIMED").map(doc=>updateWrite("voucher_claims",documentId(doc),{status:"EXPIRED",expiredAt:serverTimestamp(),updatedAt:serverTimestamp()},doc.updateTime!));
    if(expire.length) await commitWrites(expire);
  }
  const cutoff=jakartaDay(now-35*86400000);
  for(const collection of ["voucher_claim_limits","voucher_device_claim_limits"]) {
    // Firestore REST supports less-than filters; clean up only old rate-limit records.
    const old=await queryDocuments(collection,[{field:"dayKey",value:cutoff}],400);
    const deletes=old.filter(doc=>String(decodeDocument(doc).dayKey||"")<cutoff).map(doc=>deleteWrite(collection,documentId(doc),doc.updateTime));
    if(deletes.length) await commitWrites(deletes);
  }
  return {success:true,updated:writes.length,completed:completed.length};
}

Deno.serve(async (req:Request)=>{
  if(req.method==="OPTIONS") return new Response("ok",{headers:CORS});
  if(req.method!=="POST") return json({error:"method_not_allowed"},405);
  try {
    const body=await req.json().catch(()=>null);
    if(!body||typeof body!=="object"||Array.isArray(body)) return json({error:"invalid_request"},400);
    const action=String((body as any).action||"");
    if(action==="refreshVoucherLifecycle") {
      const secret=Deno.env.get("VOUCHER_LIFECYCLE_SECRET")||"";
      if(!secret||req.headers.get("x-voucher-lifecycle-secret")!==secret) return json({error:"unauthorized"},401);
      return json(await refreshLifecycle());
    }
    const auth=await firebaseAuthGate(req,PROJECT_ID);
    if(auth.response) return auth.response;
    const claims=auth.claims!;
    const uid=String(claims.sub);
    const data=(body as any).data||{};
    let result:any;
    switch(action) {
      case "adminUpsertVoucher": result=await adminUpsert(data,uid,String(claims.adminRole||""));break;
      case "adminGenerateVoucherCodes": result=await generateCodes(data,uid,String(claims.adminRole||""));break;
      case "adminListVouchers": result=await listVouchers(String(claims.adminRole||""));break;
      case "adminGetVoucherReport": result=await reportVouchers(String(claims.adminRole||""));break;
      case "claimVoucher": result=await claim(data,uid,claims.email_verified===true);break;
      case "listMyVouchers": result=await listMine(uid);break;
      default: return json({error:"unknown_action"},404);
    }
    return json(result);
  } catch(error) {
    const status=Number((error as any)?.status)||400;
    const message=String((error as any)?.message||"request_failed");
    return json({error:message},status>=400&&status<600?status:500);
  }
});
