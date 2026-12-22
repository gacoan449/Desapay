export type TripayStatus = "PENDING" | "PROCESSING" | "SUCCESS" | "FAILED";
export function normalizeTripayStatus(value: unknown): TripayStatus | null {
  const status=String(value||"").trim().toUpperCase();
  if(["PENDING","WAITING"].includes(status))return "PENDING";
  if(["PROCESSING","IN_PROGRESS"].includes(status))return "PROCESSING";
  if(["SUCCESS","SUCCEEDED","PAID","SETTLED"].includes(status))return "SUCCESS";
  if(["FAILED","FAIL","CANCELLED","CANCELED","EXPIRED"].includes(status))return "FAILED";
  return null;
}
export async function verifyTripaySignature(rawBody:string,supplied:string,secret:string):Promise<boolean>{
  if(!rawBody||!secret)return false;
  const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
  const signature=await crypto.subtle.sign("HMAC",key,new TextEncoder().encode(rawBody));
  const expected=Array.from(new Uint8Array(signature),v=>v.toString(16).padStart(2,"0")).join("");
  const received=supplied.replace(/^sha256=/i,"").trim().toLowerCase();
  if(!received||received.length!==expected.length)return false;
  let mismatch=0;for(let i=0;i<expected.length;i++)mismatch|=expected.charCodeAt(i)^received.charCodeAt(i);
  return mismatch===0;
}
export async function tripayEventId(payload:Record<string,unknown>):Promise<string>{
  const source=`${String(payload.reference||"").trim()}\n${String(payload.merchant_ref||"").trim()}\n${String(payload.status||"")}\n${String(payload.paid_at??"")}`;
  const digest=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(source));
  return `tripay_${Array.from(new Uint8Array(digest),v=>v.toString(16).padStart(2,"0")).join("")}`;
}
