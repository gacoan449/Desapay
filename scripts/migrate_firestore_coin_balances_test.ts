import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { inspectLegacy } from "./migrate_firestore_coin_balances.ts";
Deno.test("legacy import dry-run reports duplicates, corrupt balances and expired lots",()=>{
 const report=inspectLegacy([
  {uid:"a",coin_balance:18,coin_lots:[{remaining:8,expires_at:"2099-01-01T00:00:00Z"}]},
  {uid:"a",coin_balance:18},{uid:"b",coin_balance:-1},{uid:"c",coin_balance:"broken"},
  {uid:"d",coin_balance:12,coin_lots:[{remaining:12,expires_at:"2000-01-01T00:00:00Z"}]},
 ]);
 assertEquals(report.usersProcessed,4);
 assertEquals(report.sourceTotal,48);
 assertEquals(report.readyTotal,30);
 assertEquals(report.duplicatesSkipped,1);
 assertEquals(report.rows[0].key,"firestore_migration:a");
 assertEquals(report.anomalies.some(x=>x.includes("expired_lot")),true);
});
Deno.test("repeated dry-run fixture has deterministic idempotency keys",()=>{
 const input=[{uid:"x",coin_balance:9}];
 assertEquals(inspectLegacy(input).rows,inspectLegacy(input).rows);
});
