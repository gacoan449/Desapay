"use strict";

function expectedPriceMatches(expectedPrice, trustedPrice) {
  if (expectedPrice === null || expectedPrice === undefined || typeof expectedPrice === "boolean") return false;
  if (typeof expectedPrice === "string" && !expectedPrice.trim()) return false;
  const expected = Number(expectedPrice);
  return Number.isSafeInteger(expected) && Number.isSafeInteger(trustedPrice) && expected === trustedPrice;
}

module.exports = {expectedPriceMatches};
