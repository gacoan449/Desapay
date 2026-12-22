import { createHash } from "node:crypto";
import { createWrite, commitWrites } from "../_shared/firestore_rest.ts";
import { lookupDigiflazzTransaction } from "../ppob/providers/digiflazz_transaction.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const SECRET = Deno.env.get("PPOB_RECONCILE_SECRET") || "";
type Json = Record<string, unknown>;
function json(body: Json, status = 200): Response {
  return Response.json(body, { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
}
function text(value: unknown, max = 300): string { return typeof value === "string" ? value.trim().slice(0,max) : ""; }
function equal(a: string,b: string): boolean {
  if (!a || a.length !== b.length) return false;
  let diff=0; for(let i=0;i<a.length;i++) diff |= a.charCodeAt(i)^b.charCodeAt(i); return diff===0;
}
function credentials() {
  const username=Deno.env.get("DIGIFLAZZ_USERNAME")||"", apiKey=Deno.env.get("DIGIFLAZZ_API_KEY")||"";
  if(!username||!apiKey) throw new Error("digiflazz_credentials_missing");
  return {username,apiKey,baseUrl:(Deno.env.get("DIGIFLAZZ_PROXY_URL")||"https://api.digiflazz.com/v1").replace(/\/$/,"")};
}
function eventId(txId: string, result: unknown): string {
  return `reconcile:${txId}:${createHash("sha256").update(JSON.stringify(result),"utf8").digest("hex")}`;
}
async function rest(path: string, init: RequestInit = {}) {
  if(!SUPABASE_URL||!SERVICE_KEY) throw new Error("backend_not_configured");
  const response=await fetch(`${SUPABASE_URL}/rest/v1/${path}`,{
    ...init,headers:{apikey:SERVICE_KEY,authorization:`Bearer ${SERVICE_KEY}`,"content-type":"application/json",...(init.headers||{})},
  });
  const body=await response.json().catch(()=>null);
  if(!response.ok) throw new Error(`backend_http_${response.status}`);
  return body;
}
async function notify(tx: Json,status: string) {
  if(status!=="SUCCEEDED"&&status!=="FAILED") return;
  const id=`ppob_${String(tx.id)}_${status.toLowerCase()}`;
  const success=status==="SUCCEEDED";
  try {
    await commitWrites([createWrite("notifikasi",id,{
      uid:tx.user_id,tipe:"transaksi",judul:success?"Transaksi berhasil":"Transaksi gagal",
      pesan:success?`Transaksi ${text(tx.product_name||tx.sku,100)} berhasil.`:"Transaksi gagal. Saldo yang ditahan telah dilepas.",
      status:success?"sukses":"gagal",transactionId:tx.ref_id,timestamp:new Date().toISOString(),
    })]);
  } catch { /* provider event and ledger are authoritative; notification can be repaired */ }
}

Deno.serve(async (request)=>{
  if(request.method!=="POST") return json({error:"method_not_allowed"},405);
  const supplied=request.headers.get("x-reconcile-secret")||"";
  if(!SECRET||!equal(SECRET,supplied)) return json({error:"unauthorized"},401);
  try {
    const released=await rest("rpc/release_expired_ppob_reservations",{method:"POST",body:"{}"});
    const cutoff=new Date(Date.now()-120_000).toISOString();
    const query=new URLSearchParams({
      select:"id,user_id,ref_id,sku,customer_no,product_name,status,amount,reserved_amount,debit_applied,reversal_applied",
      status:"in.(SUBMITTING,PENDING_PROVIDER,UNKNOWN)",
      updated_at:`lt.${cutoff}`,
      order:"updated_at.asc",
      limit:"100",
    });
    const rows=await rest(`wallet_provider_transactions?${query.toString()}`) as Json[];
    let processed=0,success=0,failed=0,unknown=0,pending=0;
    for(const tx of rows||[]) {
      try {
        const result=await lookupDigiflazzTransaction(credentials(),{
          buyerSkuCode:text(tx.sku,100),customerNo:text(tx.customer_no,100),refId:text(tx.ref_id,180),
        });
        const event=eventId(String(tx.id),result);
        const saved=await rest("rpc/record_ppob_provider_result",{
          method:"POST",
          body:JSON.stringify({
            p_transaction_id:tx.id,p_event_id:event,
            p_payload_hash:createHash("sha256").update(JSON.stringify(result),"utf8").digest("hex"),
            p_outcome:result.outcome,p_provider_status:result.providerStatus,
            p_provider_reference:result.providerReference,p_message:result.message,p_response:result.raw??{},
          }),
        });
        processed++;
        if(saved?.status==="SUCCEEDED"){success++;await notify(tx,"SUCCEEDED");}
        else if(saved?.status==="FAILED"){failed++;await notify(tx,"FAILED");}
        else if(saved?.status==="UNKNOWN") unknown++;
        else pending++;
      } catch(error) {
        console.error("PPOB reconciliation item failed",String(tx.id),error instanceof Error?error.message:"unknown");
      }
    }
    return json({success:true,released:typeof released==="number"?released:0,processed,successCount:success,failedCount:failed,unknownCount:unknown,pendingCount:pending});
  } catch(error) {
    console.error("PPOB reconciliation failed",error instanceof Error?error.message:"unknown");
    return json({error:"reconciliation_failed"},503);
  }
});
