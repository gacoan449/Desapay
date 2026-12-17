"use strict";

const assert = require("node:assert/strict");
const {expectedPriceMatches} = require("../transactionPrice.js");

assert.equal(expectedPriceMatches(12500, 12500), true, "harga sama harus lolos");
assert.equal(expectedPriceMatches(12500, 13000), false, "harga berbeda harus ditolak");
assert.equal(expectedPriceMatches(undefined, 12500), false, "expectedPrice wajib ada");
assert.equal(expectedPriceMatches("invalid", 12500), false, "expectedPrice invalid harus ditolak");

let balance = 50000;
const expectedPrice = 12500;
const trustedPrice = 13000;
if (expectedPriceMatches(expectedPrice, trustedPrice)) balance -= trustedPrice;
assert.equal(balance, 50000, "penolakan harga tidak boleh mengubah saldo");
console.log("transaction price guard tests passed");
