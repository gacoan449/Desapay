import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { createHash } from "node:crypto";
import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import {
  commitWrites, createWrite, decodeDocument, documentId, getDocument,
  queryDocuments, updateWrite,
} from "../_shared/firestore_rest.ts";

import { attachCors, corsPreflightResponse, withCorsJson } from "../_shared/cors.ts";

const PROJECT_ID=Deno.env.get("FIREBASE_PROJECT_ID")||"desapay-staging";
const SUPABASE_URL=Deno.env.get("SUPABASE_URL")||"";
const SERVICE_KEY=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
type Json=Record<string,unknown>;
function text(value:unknown,max=500):string{return typeof value==="string"?value.trim().slice(0,max):"";}
function integer(value:unknown):number|null{const n=typeof value==="number"?value:typeof value==="string"&&/^\d+$/.test(value)?Number(value):NaN;return Number.isSafeInteger(n)?n:null;}
function sha(value:string):string{return createHash("sha256").update(value,"utf8").digest("hex");}
function serviceHeaders(extra:HeadersInit={}):Headers{const h=new Headers(extra);h.set("apikey",SERVICE_KEY);h.set("authorization",`Bearer ${SERVICE_KEY}`);h.set("content-type","application/json");return h;}
async function rpc(name:string,args:Json){if(!SUPABASE_URL||!SERVICE_KEY)throw new Error("backend_not_configured");const r=await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`,{method:"POST",headers:serviceHeaders(),body:JSON.stringify(args)});const v=await r.json().catch(()=>null);if(!r.ok)throw new Error(text(v?.message||v?.details||v?.hint,250)||`rpc_${r.status}`);return v;}
async function rest(path:string,init:RequestInit={}){if(!SUPABASE_URL||!SERVICE_KEY)throw new Error("backend_not_configured");const r=await fetch(`${SUPABASE_URL}/rest/v1/${path}`,{...init,headers:serviceHeaders(init.headers)});const v=await r.json().catch(()=>null);if(!r.ok)throw new Error(`rest_${r.status}`);return v;}
async function adminActor(request:Request,allowed:string[]){const token=request.headers.get("authorization")?.replace(/^Bearer\s+/i,"")||"";if(!token)return null;const claims=await verifyFirebaseIdToken(token,{projectId:PROJECT_ID});if(!claims)return null;const role=text(claims.adminRole,40);const firebase=claims.firebase&&typeof claims.firebase==="object"?claims.firebase as Json:{};if(!allowed.includes(role)||firebase.sign_in_second_factor!=="totp")return null;const apiKey=Deno.env.get("FIREBASE_WEB_API_KEY")||"";if(!apiKey)throw new Error("admin_claim_verification_not_configured");const r=await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`,{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({idToken:token})});if(!r.ok)throw new Error("admin_claim_verification_failed");const p=await r.json() as Json;const u=Array.isArray(p.users)?p.users[0] as Json|undefined:undefined;if(!u||u.disabled===true||u.localId!==claims.sub)return null;let attrs=u.customAttributes;if(typeof attrs==="string"){try{attrs=JSON.parse(attrs);}catch{return null;}}if(!attrs||typeof attrs!=="object"||(attrs as Json).adminRole!==role)return null;return{uid:String(claims.sub),role};}
async function userProfile(uid:string):Promise<Json>{const doc=await getDocument(`users/${encodeURIComponent(uid)}`);if(!doc)throw new Error("user_not_found");return decodeDocument(doc) as Json;}
function sourceTime(updateTime:string|undefined):string{return updateTime||new Date(0).toISOString();}
function accountDisabled(profile:Json):boolean{
  const status=text(profile.status||profile.accountStatus,40).toLowerCase();
  return profile.disabled===true||profile.isActive===false||["disabled","suspended","blocked","nonaktif","dibekukan"].includes(status);
}
async function syncProduct(id:string){const doc=await getDocument(`belanjaku_products/${encodeURIComponent(id)}`);if(!doc)throw new Error("belanjaku_product_not_found");const p=decodeDocument(doc) as Json;const price=integer(p.price),stock=integer(p.stock);if(price===null||price<=0||stock===null||stock<0)throw new Error("belanjaku_product_invalid");await rpc("sync_belanjaku_product",{p_id:id,p_name:text(p.name||id,200),p_unit:text(p.unit||"pcs",30),p_price:price,p_stock:stock,p_is_active:p.isActive===true,p_status:text(p.status||"unavailable",40),p_source_updated_at:sourceTime(doc.updateTime)});}
async function syncArea(id:string){const doc=await getDocument(`belanjaku_delivery_areas/${encodeURIComponent(id)}`);if(!doc)throw new Error("belanjaku_area_not_found");const a=decodeDocument(doc) as Json;await rpc("sync_belanjaku_area",{p_id:id,p_name:text(a.name||id,150),p_subdistrict:text(a.subdistrict,150),p_is_active:a.isActive===true,p_source_updated_at:sourceTime(doc.updateTime)});}
async function syncVoucher(code:string){const doc=await getDocument(`belanjaku_vouchers/${encodeURIComponent(code)}`);if(!doc)throw new Error("belanjaku_voucher_not_found");const v=decodeDocument(doc) as Json;const value=integer(v.value),limit=integer(v.usageLimit),used=integer(v.usedCount),min=integer(v.minSubtotal);if(value===null||limit===null||used===null)throw new Error("belanjaku_voucher_invalid");await rpc("sync_belanjaku_voucher",{p_code:code,p_discount_type:text(v.discountType,20),p_value:value,p_max_discount:integer(v.maxDiscount),p_min_subtotal:min??0,p_usage_limit:limit,p_used_count:used,p_starts_at:typeof v.startsAt==="string"?v.startsAt:null,p_ends_at:typeof v.endsAt==="string"?v.endsAt:null,p_is_active:v.isActive===true,p_source_updated_at:sourceTime(doc.updateTime)});}
async function syncCouriers(){const docs=await queryDocuments("users",[{field:"role",value:"courier"}],500);const rows=docs.map(doc=>{const u=decodeDocument(doc) as Json;const areas=Array.isArray(u.serviceAreaIds)?u.serviceAreaIds.filter(x=>typeof x==="string").map(x=>String(x).trim()).filter(Boolean).slice(0,50):[];return{user_id:documentId(doc),display_name:text(u.nama||u.name||u.displayName,150),service_area_ids:areas,is_active:!accountDisabled(u)};});if(rows.length)await rest("belanjaku_couriers?on_conflict=user_id",{method:"POST",headers:{"Prefer":"resolution=merge-duplicates,return=minimal"},body:JSON.stringify(rows)});}
function errorStatus(message:string):number{return message.includes("not_found")?404:message.includes("unavailable")||message.includes("not_released")||message.includes("insufficient")||message.includes("conflict")||message.includes("stock")?409:message.includes("forbidden")||message.includes("not_active")?403:message.includes("backend_not_configured")?503:400;}

Deno.serve(async(request)=>{
  if(request.method==="OPTIONS")return corsPreflightResponse(request);
  const json=(value:unknown,status=200)=>withCorsJson(request,value,status);
  if(request.method!=="POST")return json({error:"method_not_allowed"},405);
  const auth=await firebaseAuthGate(request,PROJECT_ID);if(auth.response||!auth.claims)return auth.response?attachCors(request,auth.response):json({error:"unauthorized"},401);
  let body:Json;try{body=await request.json() as Json;}catch{return json({error:"invalid_json"},400);}
  const data=body.data&&typeof body.data==="object"&&!Array.isArray(body.data)?body.data as Json:body;
  const action=text(body.action,50),uid=text(auth.claims.sub,128);
  try{
    if(action==="create_order"){
      const profile=await userProfile(uid);
      if(profile.role!=="user"||accountDisabled(profile)) return json({error:"account_not_allowed"},403);
      const paymentMethod=text(data.paymentMethod,20).toUpperCase(),areaId=text(data.areaId,128);
      const address=text(data.address,1000),phone=text(data.phone,40),voucherCode=text(data.voucherCode,24).toUpperCase();
      const userVoucherId=text(data.userVoucherId??data.user_voucher_id,64);
      const requestId=text(data.requestId,32);
      const coinAmount=integer(data.coinAmount??data.coin_amount)??0;
      const checkoutKey=text(data.idempotencyKey||data.idempotency_key,128)||`belanjaku:${sha(uid+":"+requestId)}`;
      const rawItems=Array.isArray(data.items)?data.items:[];
      if(!["COD","BALANCE"].includes(paymentMethod)||coinAmount<0||!areaId||address.length<8||!phone||!/^[A-Fa-f0-9]{32}$/.test(requestId)||rawItems.length<1||rawItems.length>30) return json({error:"invalid_order_input"},400);
      const items:{productId:string;quantity:number}[]=[];const seen=new Set<string>();
      for(const item of rawItems){const productId=text((item as Json)?.productId,128);const quantity=integer((item as Json)?.quantity);if(!productId||seen.has(productId)||quantity===null||quantity<1||quantity>100)return json({error:"invalid_order_item"},400);seen.add(productId);items.push({productId,quantity});}
      for(const item of items)await syncProduct(item.productId);
      await syncArea(areaId);
      if(voucherCode){if(!/^[A-Z0-9-]{3,24}$/.test(voucherCode))return json({error:"invalid_voucher_code"},400);await syncVoucher(voucherCode).catch(()=>undefined);}
      const fingerprintData:Json={paymentMethod,areaId,address,phone,items,coinAmount};if(voucherCode)fingerprintData.voucherCode=voucherCode;if(userVoucherId)fingerprintData.userVoucherId=userVoucherId;
      const requestFingerprint=sha(JSON.stringify(fingerprintData));
      const orderId=sha(uid+":"+requestId);
      const pinAuthorizationId=text(data.pinAuthorizationId,64).toLowerCase();
      if(paymentMethod==="BALANCE"&&!/^[a-f0-9]{64}$/.test(pinAuthorizationId))return json({error:"pin_authorization_required"},412);
      // Lock user_voucher atomically when supplied (anti double-redeem); discount is calculated strictly server-side.
      let lockedUserVoucher:Json|null=null;
      if(userVoucherId){
        const lockRes=await rpc("redeem_voucher_atomic",{
          p_user_id:uid,p_category:"BELANJAKU",p_subtotal:Math.max(0,integer(data.estimatedSubtotal??0)??0),
          p_order_ref:orderId,p_idempotency_key:`belanjaku-lock:${orderId}`,
          p_user_voucher_id:userVoucherId,p_voucher_code:voucherCode||null,p_mode:"LOCK",
        });
        if(lockRes?.ok!==true){
          return json({error:lockRes?.error_code||"VOUCHER_REDEEM_FAILED",message:lockRes?.message||"Voucher tidak dapat digunakan."},Number(lockRes?.http_status)||409);
        }
        lockedUserVoucher=lockRes;
      }
      try{
        const result=await rpc("belanjaku_create_order",{
          p_user_id:uid,p_request_id:requestId,p_request_fingerprint:requestFingerprint,p_order_id:orderId,
          p_payment_method:paymentMethod,p_area_id:areaId,p_address:address,p_phone:phone,
          p_voucher_code:voucherCode||null,p_items:items,
          p_authorization_hash:paymentMethod==="BALANCE"?sha(pinAuthorizationId):null,
          p_customer_name:text(profile.nama||profile.name||profile.displayName,150),
          p_coin_amount:coinAmount,p_idempotency_key:checkoutKey,
        });
        if(lockedUserVoucher){
          const settlement=await rpc("settle_voucher_for_order",{
            p_category:"BELANJAKU",p_order_ref:orderId,p_idempotency_key:`belanjaku-settle:${orderId}`,
            p_user_id:uid,p_allow_missing:false,
          });
          if(settlement?.ok!==true) throw new Error("belanjaku_voucher_settlement_failed");
          return json({...result,voucherDiscountServer:Number(lockedUserVoucher.discount_amount??result?.discount??0),userVoucherId:lockedUserVoucher.user_voucher_id});
        }
        return json(result);
      }catch(orderError){
        if(lockedUserVoucher?.user_voucher_id){
          await rpc("settle_voucher_for_order",{
            p_category:"BELANJAKU",p_order_ref:orderId,p_idempotency_key:`belanjaku-failure:${orderId}`,
            p_user_id:uid,p_allow_missing:true,
          }).catch(()=>undefined);
        }
        throw orderError;
      }
    }
    if(action==="admin_process_order"){
      const actor=await adminActor(request,["ops","super_admin"]);if(!actor)return json({error:"forbidden"},403);await writeAdminAudit({actorUid:actor.uid,actorRole:actor.role,action,resourceType:"belanjaku",metadata:data,request});
      const orderId=text(data.orderId,64),decision=text(data.action,30).toUpperCase(),reason=text(data.reason,500);
      if(!orderId||!["CONFIRM","ASSIGN_AUTO","CANCEL"].includes(decision))return json({error:"invalid_order_action"},400);
      if(decision==="ASSIGN_AUTO")await syncCouriers();
      const key=text(data.idempotencyKey||data.idempotency_key,128)||`belanjaku-${sha(actor.uid+":"+orderId+":"+decision+":"+reason).slice(0,48)}`;
      const result=await rpc("belanjaku_admin_process_order",{p_order_id:orderId,p_action:decision,p_actor_uid:actor.uid,p_actor_role:actor.role,p_idempotency_key:key,p_reason:reason});
      if(decision==="CANCEL" && result?.status==="CANCELLED"){
        await rpc("settle_voucher_for_order",{
          p_category:"BELANJAKU",p_order_ref:orderId,p_idempotency_key:`belanjaku-admin-cancel:${orderId}`,
          p_user_id:null,p_allow_missing:false,
        });
      }
      return json(result);
    }
    if(action==="courier_update_order"){
      const profile=await userProfile(uid);if(profile.role!=="courier"||accountDisabled(profile))return json({error:"courier_not_allowed"},403);
      const orderId=text(data.orderId,64),decision=text(data.action,30).toUpperCase();
      if(!orderId||!["ACCEPT","PICK_UP","START_DELIVERY","DELIVER"].includes(decision))return json({error:"invalid_courier_action"},400);
      await rest("belanjaku_couriers?on_conflict=user_id",{method:"POST",headers:{"Prefer":"resolution=merge-duplicates,return=minimal"},body:JSON.stringify([{user_id:uid,display_name:text(profile.nama||profile.name||profile.displayName,150),service_area_ids:Array.isArray(profile.serviceAreaIds)?profile.serviceAreaIds:[],is_active:!accountDisabled(profile)}])});
      const key=text(data.idempotencyKey||data.idempotency_key,128)||`courier-${sha(uid+":"+orderId+":"+decision+":"+String(data.codCollected===true)).slice(0,48)}`;
      const result=await rpc("belanjaku_courier_update_order",{p_order_id:orderId,p_courier_uid:uid,p_action:decision,p_cod_collected:data.codCollected===true,p_idempotency_key:key});
      return json(result);
    }
    if(action==="set_release"){
      const actor=await adminActor(request,["ops","super_admin"]);if(!actor)return json({error:"forbidden"},403);
      await writeAdminAudit({actorUid:actor.uid,actorRole:actor.role,action,resourceType:"belanjaku",metadata:data,request});
      const enabled=data.enabled===true;
      const settingsDoc=await getDocument("settings/belanjaku");
      const settings=settingsDoc?decodeDocument(settingsDoc) as Json:{};
      const shippingFee=integer(settings.shippingFee)||0;
      const key=text(data.idempotencyKey||data.idempotency_key,128)||`release-${sha(actor.uid+":"+String(enabled)+":"+shippingFee).slice(0,48)}`;
      const result=await rpc("belanjaku_set_release",{p_enabled:enabled,p_shipping_fee:shippingFee,p_actor_uid:actor.uid,p_actor_role:actor.role,p_idempotency_key:key});
      if(settingsDoc)await commitWrites([updateWrite("settings","belanjaku",{releaseEnabled:enabled,shippingFee},settingsDoc.updateTime||"")]);
      else await commitWrites([createWrite("settings","belanjaku",{releaseEnabled:enabled,shippingFee})]);
      return json(result);
    }
    if(action==="set_courier_role"){
      const actor=await adminActor(request,["ops","super_admin"]);if(!actor)return json({error:"forbidden"},403);
      await writeAdminAudit({actorUid:actor.uid,actorRole:actor.role,action,resourceType:"belanjaku",metadata:data,request});
      const targetUid=text(data.uid,128),makeCourier=data.makeCourier===true;
      if(!targetUid||targetUid===actor.uid)return json({error:"invalid_target"},400);
      const targetDoc=await getDocument(`users/${encodeURIComponent(targetUid)}`);if(!targetDoc)return json({error:"user_not_found"},404);
      const target=decodeDocument(targetDoc) as Json;if(target.role==="admin")return json({error:"admin_target_forbidden"},409);
      const areas=Array.isArray(data.serviceAreaIds)?[...new Set(data.serviceAreaIds.filter(x=>typeof x==="string").map(x=>String(x).trim()).filter(Boolean))].slice(0,50):[];
      const key=text(data.idempotencyKey||data.idempotency_key,128)||`courier-role-${sha(actor.uid+":"+targetUid+":"+String(makeCourier)+":"+areas.join(",")).slice(0,48)}`;
      const result=await rpc("belanjaku_set_courier_role",{p_user_id:targetUid,p_make_courier:makeCourier,p_service_area_ids:areas,p_display_name:text(target.nama||target.name||target.displayName,150),p_actor_uid:actor.uid,p_actor_role:actor.role,p_idempotency_key:key});
      const now:Json={role:makeCourier?"courier":"user",courierApproved:makeCourier,courierApprovedBy:actor.uid,courierApprovedAt:new Date().toISOString(),updatedAt:new Date().toISOString()};
      if(makeCourier)now.serviceAreaIds=areas;
      await commitWrites([updateWrite("users",targetUid,now,targetDoc.updateTime||"",makeCourier?[]:["serviceAreaIds"])]);
      return json(result);
    }
    return json({error:"invalid_action"},400);
  }catch(error){const message=error instanceof Error?error.message:"belanjaku_operation_failed";return json({error:message},errorStatus(message));}
});
