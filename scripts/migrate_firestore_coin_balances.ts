// Legacy Firestore coin backfill. Safe by default: without --apply it never writes.
type LegacyRow = { uid: string; coin_balance?: unknown; coinBalance?: unknown; coin_lots?: unknown[]; coinLots?: unknown[] };
type Report = { usersProcessed:number; sourceTotal:number; readyTotal:number; duplicatesSkipped:number; anomalies:string[]; rows:Array<{uid:string;amount:number;key:string;outcome:string}> };
export function inspectLegacy(rows: LegacyRow[]): Report {
 const report:Report={usersProcessed:0,sourceTotal:0,readyTotal:0,duplicatesSkipped:0,anomalies:[],rows:[]};
 const seen=new Set<string>();
 for(const row of rows){
  const uid=typeof row.uid==="string"?row.uid.trim():"";
  if(!uid){report.anomalies.push("missing_uid");continue;}
  report.usersProcessed++;
  const raw=row.coin_balance??row.coinBalance??0;
  if(typeof raw!=="number"||!Number.isSafeInteger(raw)){report.anomalies.push(uid+":corrupt_balance");continue;}
  if(raw<0){report.anomalies.push(uid+":negative_balance");continue;}
  report.sourceTotal+=raw;
  if(seen.has(uid)){report.duplicatesSkipped++;report.anomalies.push(uid+":duplicate_document");continue;}
  seen.add(uid);
  const lots=Array.isArray(row.coin_lots)?row.coin_lots:Array.isArray(row.coinLots)?row.coinLots:[];
  for(const lot of lots){
   if(!lot||typeof lot!=="object"){report.anomalies.push(uid+":corrupt_lot");continue;}
   const l=lot as Record<string,unknown>,amount=l.remaining??l.remaining_amount??0,expiry=l.expires_at??l.expiresAt;
   if(typeof amount!=="number"||!Number.isSafeInteger(amount)||amount<0){report.anomalies.push(uid+":corrupt_lot_amount");continue;}
   if(typeof expiry==="string"&&Number.isFinite(Date.parse(expiry))&&Date.parse(expiry)<=Date.now()) report.anomalies.push(uid+":expired_lot:"+amount);
  }
  report.readyTotal+=raw;
  report.rows.push({uid,amount:raw,key:"firestore_migration:"+uid,outcome:raw===0?"SKIPPED_ZERO":"READY"});
 }
 return report;
}
async function main(){
 const args=Deno.args,apply=args.includes("--apply"),fixture=args.includes("--fixture");
 const file=args.find(a=>!a.startsWith("--"))??"";
 const rows:LegacyRow[]=fixture?JSON.parse(await Deno.readTextFile(new URL("./fixtures/firestore_coin_export.json",import.meta.url))):JSON.parse(await Deno.readTextFile(file));
 const report=inspectLegacy(rows);
 console.log(JSON.stringify({...report,mode:apply?"APPLY":"DRY_RUN"},null,2));
 if(!apply)return;
 const url=Deno.env.get("SUPABASE_URL")||"",key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
 if(!url||!key)throw new Error("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required for --apply");
 for(const row of report.rows){
  if(row.outcome!=="READY")continue;
  const response=await fetch(url.replace(/\/$/,"")+"/rest/v1/rpc/coin_import_legacy_balance",{
   method:"POST",headers:{apikey:key,authorization:"Bearer "+key,"content-type":"application/json"},
   body:JSON.stringify({p_user_id:row.uid,p_amount:row.amount,p_idempotency_key:row.key}),
  });
  if(!response.ok)throw new Error("import_failed:"+row.uid+":"+response.status+":"+await response.text());
  const result=await response.json();console.log(JSON.stringify({uid:row.uid,result}));
 }
}
if(import.meta.main)await main();
