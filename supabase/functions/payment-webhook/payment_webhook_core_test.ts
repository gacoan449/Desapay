import { normalizeTripayStatus, tripayEventId, verifyTripaySignature } from "./payment_webhook_core.ts";
Deno.test("TriPay verifies raw-body HMAC SHA256 and rejects tampering",async()=>{
 const raw='{"merchant_ref":"dp-1","reference":"tr-1","status":"PAID","total_amount":10000}';
 const secret="test-secret";
 const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
 const sig=await crypto.subtle.sign("HMAC",key,new TextEncoder().encode(raw));
 const hex=Array.from(new Uint8Array(sig),v=>v.toString(16).padStart(2,"0")).join("");
 if(!await verifyTripaySignature(raw,"sha256="+hex,secret))throw new Error("valid TriPay signature rejected");
 if(await verifyTripaySignature(raw+" ", "sha256="+hex,secret))throw new Error("tampered raw body accepted");
 if(await verifyTripaySignature(raw,"sha256="+"0".repeat(64),secret))throw new Error("invalid signature accepted");
});
Deno.test("TriPay event id is deterministic and changes with signed fields",async()=>{
 const p={merchant_ref:"dp-1",reference:"tr-1",status:"PAID",paid_at:"2026-12-22T00:00:00Z"};
 if(await tripayEventId(p)!==await tripayEventId(p))throw new Error("event id is unstable");
 if(await tripayEventId(p)===await tripayEventId({...p,status:"FAILED"}))throw new Error("changed event reused id");
});
Deno.test("TriPay status mapping rejects unknown values",()=>{
 if(normalizeTripayStatus("PAID")!=="SUCCESS"||normalizeTripayStatus("EXPIRED")!=="FAILED"||normalizeTripayStatus("PROCESSING")!=="PROCESSING"||normalizeTripayStatus("other")!==null)throw new Error("status mapping mismatch");
});
