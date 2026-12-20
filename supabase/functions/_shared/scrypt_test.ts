import { scrypt } from "npm:scrypt-js@3.0.1";
import { assertEquals, assertNotEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

const PIN = "482951";
const SALT = "0123456789abcdef0123456789abcdef";
const EXPECTED = "c5feab3f975b3d6f42923621c7f38696780621eb27ab75d38d8bcb0987c1d3fb563998e27bc5bfe7b32983e7aa5ae08c68eff108a55a926d486e3b4bba6951d7";
const encoder = new TextEncoder();

function derive(pin: string, salt: string): Promise<string> {
  return new Promise((resolve, reject) => {
    scrypt(encoder.encode(pin), encoder.encode(salt), 16_384, 8, 1, 64, (error, progress, key) => {
      if (error) reject(error);
      else if (key) resolve(Array.from(key, (b) => b.toString(16).padStart(2, "0")).join(""));
    });
  });
}

Deno.test("scrypt-js matches Node crypto.scrypt reference vector", async () => {
  const started = performance.now();
  const actual = await derive(PIN, SALT);
  const elapsedMs = performance.now() - started;
  assertEquals(actual, EXPECTED);
  assertNotEquals(await derive("482952", SALT), EXPECTED);
  console.log(`scrypt-js N=16384,r=8,p=1,dkLen=64: ${elapsedMs.toFixed(1)}ms`);
});

Deno.test("legacy salt is interpreted as UTF-8 text, not hex bytes", async () => {
  const wrong = await derive(PIN, "0123456789abcdef0123456789abcdef");
  assertEquals(wrong, EXPECTED);
});
