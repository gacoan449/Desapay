import { assertEquals, assertNotEquals } from "jsr:@std/assert@1";
import { normalizePinRequest } from "../_shared/pin_request.ts";

Deno.test("normalizes SupabaseBusinessFunctions action/data envelope", () => {
  assertEquals(normalizePinRequest({
    action: "authorize_purchase",
    data: { pin: "246810", requestId: "request-1", sku: "DATA1", customerNo: "081234567890" },
  }), {
    action: "authorize_purchase", pin: "246810", requestId: "request-1",
    sku: "DATA1", customerNo: "081234567890",
  });
});

Deno.test("keeps direct flat PIN requests compatible", () => {
  assertEquals(normalizePinRequest({ action: "verify", pin: "246810" }), {
    action: "verify", pin: "246810",
  });
});

Deno.test("does not allow nested data to override the outer action", () => {
  const result = normalizePinRequest({
    action: "authorize_purchase",
    data: { action: "authorize_withdrawal", pin: "246810" },
  });
  assertEquals(result?.action, "authorize_purchase");
});

Deno.test("rejects non-object request bodies", () => {
  assertEquals(normalizePinRequest(null), null);
  assertEquals(normalizePinRequest([]), null);
  assertNotEquals(normalizePinRequest({ action: "verify" }), null);
});
