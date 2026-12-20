import { scrypt } from "npm:scrypt-js@3.0.1";

const PIN = "482951";
const SALT = "0123456789abcdef0123456789abcdef";
const EXPECTED = "c5feab3f975b3d6f42923621c7f38696780621eb27ab75d38d8bcb0987c1d3fb563998e27bc5bfe7b32983e7aa5ae08c68eff108a55a926d486e3b4bba6951d7";
const encoder = new TextEncoder();

function derive(pin: string, salt: Uint8Array): Promise<string> {
  return new Promise((resolve, reject) => {
    scrypt(encoder.encode(pin), salt, 16_384, 8, 1, 64, (error, _progress, key) => {
      if (error) reject(error);
      else if (key) resolve(Array.from(key, (b) => b.toString(16).padStart(2, "0")).join(""));
    });
  });
}

Deno.test("scrypt-js matches Node crypto.scrypt reference vector and reports runtime", async () => {
  const started = performance.now();
  const actual = await derive(PIN, encoder.encode(SALT));
  const elapsedMs = performance.now() - started;
  if (actual !== EXPECTED) throw new Error("scrypt-js parity mismatch with Node reference vector");
  if (await derive("482952", encoder.encode(SALT)) === EXPECTED) {
    throw new Error("different PIN unexpectedly matched reference hash");
  }
  console.log(`scrypt-js N=16384,r=8,p=1,dkLen=64: ${elapsedMs.toFixed(1)}ms`);
});

Deno.test("legacy salt uses the UTF-8 text representation", async () => {
  const hexBytes = new Uint8Array(SALT.match(/.{2}/g)!.map((pair) => Number.parseInt(pair, 16)));
  const wrong = await derive(PIN, hexBytes);
  if (wrong === EXPECTED) throw new Error("hex-decoded salt must not match the legacy UTF-8 salt vector");
});
