import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { classifyWrite, isAllowedSupabaseReadSql } from "./index.ts";

Deno.test("Supabase read SQL is enforced by the shared PR195 lexer", () => {
  assertEquals(isAllowedSupabaseReadSql("select id, name from public.customers"), true);
  assertEquals(isAllowedSupabaseReadSql("select pg_sleep(1)"), false);
  assertEquals(isAllowedSupabaseReadSql("select 1; delete from public.customers"), false);
  assertEquals(isAllowedSupabaseReadSql("select * from public.t where note = 'update'"), true);
  assertEquals(isAllowedSupabaseReadSql("select * from public.t /* unterminated"), false);
});

Deno.test("Supabase write preparation rejects ambiguous or privileged SQL", () => {
  assertEquals(classifyWrite("update public.customers set active = true where id = 1").ok, true);
  assertEquals(classifyWrite("drop table public.customers").risk, "dangerous");
  assertEquals(classifyWrite("select * from public.customers").ok, false);
  assertEquals(classifyWrite("delete from public.customers; select 1").ok, false);
  assertEquals(classifyWrite("grant all on public.customers to anon").ok, false);
});
