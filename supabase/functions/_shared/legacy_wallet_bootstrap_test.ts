import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { normalizeLegacyWalletStatus } from "./legacy_wallet_bootstrap_core.ts";

Deno.test("legacy wallet status maps known active and blocked states safely", () => {
  assertEquals(normalizeLegacyWalletStatus("Aktif"), "active");
  assertEquals(normalizeLegacyWalletStatus("suspended"), "suspended");
  assertEquals(normalizeLegacyWalletStatus("Nonaktif"), "suspended");
  assertEquals(normalizeLegacyWalletStatus("closed"), "closed");
  assertEquals(normalizeLegacyWalletStatus("pending"), "pending");
  assertEquals(normalizeLegacyWalletStatus("unexpected"), "pending");
  assertEquals(normalizeLegacyWalletStatus(undefined), "active");
});
