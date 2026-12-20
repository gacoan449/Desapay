import scryptJs from "npm:scrypt-js@3.0.1";

const scrypt = (scryptJs as unknown as {
  scrypt: (password: Uint8Array, salt: Uint8Array, N: number, r: number, p: number, dkLen: number) => Promise<Uint8Array>;
}).scrypt;

// Fixed reference produced with Node.js crypto.scryptSync(pin, saltText, 64)
// using N=16384, r=8, p=1. saltText is UTF-8 text, NOT hex-decoded bytes.
const PIN = "482951";
const SALT_TEXT = "0123456789abcdef0123456789abcdef";
const NODE_REFERENCE_HEX =
  "c5feab3f975b3d6f42923621c7f38696780621eb27ab75d38d8bcb0987c1d3fb563998e27bc5bfe7b32983e7aa5ae08c68eff108a55a926d486e3b4bba6951d7";

function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

Deno.test("Deno scrypt matches the Node.js reference (N=16384,r=8,p=1,dkLen=64)", async () => {
  const derived = await scrypt(
    new TextEncoder().encode(PIN),
    new TextEncoder().encode(SALT_TEXT),
    16_384,
    8,
    1,
    64,
  );
  if (hex(derived) !== NODE_REFERENCE_HEX) {
    throw new Error("Deno scrypt output differs from Node crypto.scryptSync reference");
  }
});

Deno.test("Deno scrypt rejects wrong PIN and preserves UTF-8 salt semantics", async () => {
  const wrongPin = await scrypt(
    new TextEncoder().encode("482952"),
    new TextEncoder().encode(SALT_TEXT),
    16_384, 8, 1, 64,
  );
  const decodedHexSalt = await scrypt(
    new TextEncoder().encode(PIN),
    Uint8Array.from(SALT_TEXT.match(/.{2}/g)!, (part) => parseInt(part, 16)),
    16_384, 8, 1, 64,
  );
  if (hex(wrongPin) === NODE_REFERENCE_HEX) throw new Error("wrong PIN matched");
  if (hex(decodedHexSalt) === NODE_REFERENCE_HEX) throw new Error("hex-decoded salt unexpectedly matched UTF-8 reference");
});
