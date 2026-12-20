"use strict";
const crypto = require("node:crypto");
const assert = require("node:assert/strict");

const pin = "482951";
const saltText = "0123456789abcdef0123456789abcdef";
const expected = "c5feab3f975b3d6f42923621c7f38696780621eb27ab75d38d8bcb0987c1d3fb563998e27bc5bfe7b32983e7aa5ae08c68eff108a55a926d486e3b4bba6951d7";
const actual = crypto.scryptSync(pin, saltText, 64, {N: 16384, r: 8, p: 1}).toString("hex");
assert.equal(actual, expected, "Node.js scrypt reference vector changed");
assert.notEqual(crypto.scryptSync("482952", saltText, 64, {N: 16384, r: 8, p: 1}).toString("hex"), expected);
assert.notEqual(crypto.scryptSync(pin, Buffer.from(saltText, "hex"), 64, {N: 16384, r: 8, p: 1}).toString("hex"), expected);
console.log("Node scrypt reference test passed");
