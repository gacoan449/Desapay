import { hasFinanceTotpClaims, validAdminIdempotencyKey } from "./core.ts";
Deno.test("finance and super admin require TOTP evidence",()=>{
  if(!hasFinanceTotpClaims({adminRole:"finance",firebase:{sign_in_second_factor:"totp"}})) throw new Error("finance TOTP rejected");
  if(!hasFinanceTotpClaims({adminRole:"super_admin",firebase:{sign_in_second_factor:"totp"}})) throw new Error("super admin TOTP rejected");
  if(hasFinanceTotpClaims({adminRole:"finance",firebase:{sign_in_second_factor:"sms"}})) throw new Error("SMS accepted");
  if(hasFinanceTotpClaims({adminRole:"ops",firebase:{sign_in_second_factor:"totp"}})) throw new Error("non-finance role accepted");
});
Deno.test("admin wallet operations require explicit idempotency keys",()=>{
  if(!validAdminIdempotencyKey("adjustment-key-000001")) throw new Error("valid key rejected");
  if(validAdminIdempotencyKey("short")) throw new Error("short key accepted");
});
