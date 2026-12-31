import { writeAdminAudit } from "../_shared/admin_audit.ts";
import { createHash } from "node:crypto";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { hasFinanceTotpClaims } from "./core.ts";

import { corsPreflightResponse, withCorsJson } from "../_shared/cors.ts";

const PROJECT_ID=Deno.env.get("FIREBASE_PROJECT_ID")||"desapay-9918f";
const SUPABASE_URL=Deno.env.get("SUPABASE_URL")||"";
const SERVICE_KEY=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
type Json=Record<string,unknown>;
function text(value:unknown,max=500):string {
  return typeof value==="string"?value.trim().slice(0,max):"";
}
function integer(value:unknown):number|null {
  const n=typeof value==="number"?value:typeof value==="string"&&/^-?\d+$/.test(value)?Number(value):NaN;
  return Number.isSafeInteger(n)?n:null;
}
function hash(value:unknown):string {
  return createHash("sha256").update(JSON.stringify(value),"utf8").digest("hex");
}
async function rpc(name:string,args:Json) {
  if(!SUPABASE_URL||!SERVICE_KEY) throw new Error("wallet_backend_not_configured");
  const response=await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`,{
    method:"POST",headers:{apikey:SERVICE_KEY,authorization:`Bearer ${SERVICE_KEY}`,"content-type":"application/json"},
    body:JSON.stringify(args),
  });
  const result=await response.json().catch(()=>null);
  if(!response.ok) throw new Error(text(result?.message||result?.details||result?.hint,250)||`wallet_rpc_${response.status}`);
  return result;
}
async function listWithdrawals():Promise<Json[]> {
  if(!SUPABASE_URL||!SERVICE_KEY) throw new Error("wallet_backend_not_configured");
  const url=new URL(`${SUPABASE_URL}/rest/v1/withdrawal_requests`);
  url.searchParams.set("select","id,user_id,amount,fee_amount,status,destination_type,destination_name,destination_account,destination_account_name,transfer_proof_url,transfer_reference,review_note,created_at,reviewed_at,paid_at");
  url.searchParams.set("order","created_at.desc");
  url.searchParams.set("limit","200");
  const response=await fetch(url,{
    headers:{apikey:SERVICE_KEY,authorization:`Bearer ${SERVICE_KEY}`},
  });
  const result=await response.json().catch(()=>null);
  if(!response.ok) throw new Error("withdrawal_queue_load_failed");
  if(!Array.isArray(result)) throw new Error("withdrawal_queue_response_invalid");
  return result as Json[];
}
async function financeActor(request:Request) {
  const token=request.headers.get("authorization")?.replace(/^Bearer\s+/i,"")||"";
  if(!token) return null;
  const claims=await verifyFirebaseIdToken(token,{projectId:PROJECT_ID});
  if(!claims) return null;
  const role=text(claims.adminRole,40);
  if(!hasFinanceTotpClaims(claims)) return null;
  const apiKey=Deno.env.get("FIREBASE_WEB_API_KEY")||"";
  if(!apiKey) throw new Error("admin_claim_verification_not_configured");
  const response=await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`,{
    method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({idToken:token}),
  });
  if(!response.ok) throw new Error("admin_claim_verification_failed");
  const payload=await response.json() as Json;
  const user=Array.isArray(payload.users)?payload.users[0] as Json|undefined:undefined;
  if(!user||user.localId!==claims.sub||user.disabled===true) return null;
  let attributes=user.customAttributes;
  if(typeof attributes==="string"){try{attributes=JSON.parse(attributes);}catch{return null;}}
  if(!attributes||typeof attributes!=="object"||(attributes as Json).adminRole!==role) return null;
  return {uid:String(claims.sub),role};
}

Deno.serve(async(request)=>{
  if(request.method==="OPTIONS") return corsPreflightResponse(request);
  const json=(value:unknown,status=200)=>withCorsJson(request,value,status);
  if(request.method!=="POST") return json({error:"method_not_allowed"},405);
  let actor:{uid:string;role:string}|null;
  try{actor=await financeActor(request);}catch{return json({error:"admin_verification_unavailable"},503);}
  if(!actor) return json({error:"forbidden"},403);
  let body:Json;
  try{body=await request.json() as Json;}catch{return json({error:"invalid_json"},400);}
  const data=body.data&&typeof body.data==="object"&&!Array.isArray(body.data)?body.data as Json:body;
  const action=text(body.action,50);
  try{
    if(action==="list_withdrawals"){
      return json({withdrawals:await listWithdrawals()});
    }
    await writeAdminAudit({actorUid:actor.uid,actorRole:actor.role,action,resourceType:"wallet",metadata:data,request});
    if(action==="adjust_balance"){
      const uid=text(data.uid,128);
      const amount=integer(data.amount);
      const reason=text(data.alasan??data.reason,500);
      const key=text(data.idempotency_key??data.idempotencyKey,128);
      if(!uid||amount===null||amount===0||Math.abs(amount)>100000000||!reason||
        !/^[A-Za-z0-9_-]{16,128}$/.test(key)) return json({error:"invalid_adjustment"},400);
      const requestHash=hash({uid,amount,reason});
      const result=await rpc("adjust_wallet_balance",{
        p_actor_uid:actor.uid,p_actor_role:actor.role,p_user_id:uid,p_amount:amount,
        p_reason:reason,p_idempotency_key:key,p_request_hash:requestHash,
      });
      return json({...result,mutasiId:result.ledgerId});
    }
    if(action==="review_withdrawal"){
      const requestId=text(data.request_id??data.requestId,36);
      const decision=text(data.decision??data.action,20).toUpperCase();
      const reason=text(data.reason,500);
      const key=text(data.idempotency_key??data.idempotencyKey,128);
      const transferProofUrl=text(data.transfer_proof_url??data.transferProofUrl,500);
      const transferReference=text(data.transfer_reference??data.transferReference,128);
      if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(requestId)||
        !["APPROVE","REJECT","PAID"].includes(decision)||!/^[A-Za-z0-9_-]{16,128}$/.test(key)) {
        return json({error:"invalid_withdrawal_review"},400);
      }
      if((decision==="APPROVE"||decision==="PAID")&&!transferProofUrl&&!transferReference){
        return json({error:"transfer_proof_required"},400);
      }
      if(transferProofUrl&&!/^https:\/\/[^\s]+$/i.test(transferProofUrl)){
        return json({error:"invalid_transfer_proof_url"},400);
      }
      const requestHash=hash({requestId,decision,reason,transferProofUrl,transferReference});
      const result=await rpc("review_wallet_withdrawal",{
        p_withdrawal_id:requestId,p_action:decision,p_actor_uid:actor.uid,p_actor_role:actor.role,
        p_idempotency_key:key,p_request_hash:requestHash,p_reason:reason,
        p_transfer_proof_url:transferProofUrl||null,p_transfer_reference:transferReference||null,
      });
      return json(result);
    }
    return json({error:"invalid_action"},400);
  }catch(error){
    const message=error instanceof Error?error.message:"wallet_admin_operation_failed";
    const status=message.includes("not_found")?404:
      message.includes("insufficient")||message.includes("idempotency_conflict")||
      message.includes("reserved_balance")||message.includes("negative_wallet_balance")?409:
      message.includes("not_active")?403:message.includes("backend_not_configured")?503:400;
    return json({error:message},status);
  }
});
