type Admin={rpc:(name:string,args:Record<string,unknown>)=>PromiseLike<{data:unknown;error:unknown}>};
export type SupabaseApprovalResult={ok:true}|{ok:false;code:"approval_required"|"approval_storage_unavailable"|"approval_payload_mismatch"};
/** Direct UI execution is accepted only as a one-time confirmation; the connector still verifies the pending row, owner, project, expiry and query hash before mutation. */
export function hasExplicitUserWriteConfirmation(input:{confirm_once?:unknown;agent_approval_id?:unknown;agent_approval_token?:unknown}):boolean {
 return input.confirm_once===true && !input.agent_approval_id && !input.agent_approval_token;
}
export function supabaseApprovalPayloadMatches(
 action:"write_grant"|"prepare_write"|"execute_write",
 approvedArgs:Record<string,unknown>, body:Record<string,unknown>,
):boolean {
 const field=action==="write_grant"?"enabled":action==="prepare_write"?"query":"approval_id";
 return Object.prototype.hasOwnProperty.call(approvedArgs,field) &&
   Object.prototype.hasOwnProperty.call(body,field) && approvedArgs[field]===body[field];
}
function stable(v:unknown):string{if(Array.isArray(v))return "["+v.map(stable).join(",")+"]";if(v&&typeof v==="object"){const o=v as Record<string,unknown>;return "{"+Object.keys(o).sort().map(k=>JSON.stringify(k)+":"+stable(o[k])).join(",")+"}";}return JSON.stringify(v)??"null";}
async function hash(v:string):Promise<string>{const d=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(v));return Array.from(new Uint8Array(d),x=>x.toString(16).padStart(2,"0")).join("");}
export async function verifyUserConfirmedSupabaseGrant(
  uid:string, projectRef:string,
  loadPending:()=>Promise<{query_text:string;query_hash:string;risk_level:string;expires_at:string}|null>,
  now=Date.now(),
):Promise<SupabaseApprovalResult>{
  if(!uid||!projectRef)return {ok:false,code:"approval_required"};
  let pending:{query_text:string;query_hash:string;risk_level:string;expires_at:string}|null;
  try{pending=await loadPending();}catch{return {ok:false,code:"approval_storage_unavailable"};}
  if(!pending)return {ok:false,code:"approval_required"};
  if(pending.risk_level!=="normal"||!Number.isFinite(Date.parse(pending.expires_at))||Date.parse(pending.expires_at)<=now)
    return {ok:false,code:"approval_payload_mismatch"};
  const query=pending.query_text.trim().replace(/;\s*$/,"");
  if(await hash(query)!==pending.query_hash)return {ok:false,code:"approval_payload_mismatch"};
  return {ok:true};
}
export async function consumeSupabaseAgentApproval(admin:Admin|null,input:{uid:string;projectRef:string;toolName:string;args:Record<string,unknown>;approvalId:string;approvalToken:string}):Promise<SupabaseApprovalResult>{
 if(!admin)return {ok:false,code:"approval_storage_unavailable"};
 if(!input.uid||!input.projectRef||!input.approvalId||input.approvalToken.length<24)return {ok:false,code:"approval_required"};
 let r:{data:unknown;error:unknown};try{r=await admin.rpc("consume_agent_approval",{p_approval_id:input.approvalId,p_user_id:input.uid,p_action_type:"supabase_write",p_token_hash:await hash(input.approvalToken)});}catch{return {ok:false,code:"approval_storage_unavailable"};}
 if(r.error)return {ok:false,code:"approval_storage_unavailable"};
 if(!r.data||typeof r.data!=="object"||Array.isArray(r.data))return {ok:false,code:"approval_required"};
 const p=r.data as Record<string,unknown>,a=p.args&&typeof p.args==="object"&&!Array.isArray(p.args)?p.args as Record<string,unknown>:{};
 if(p.tool_name!==input.toolName||p.project_ref!==input.projectRef||stable(a)!==stable(input.args))return {ok:false,code:"approval_payload_mismatch"};
 return {ok:true};
}
