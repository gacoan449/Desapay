import {
  digiflazzSignature,
  DigiflazzProviderError,
  requestDigiflazzReadOnly,
} from "./digiflazz_readonly.ts";

Deno.test("price list adapter signs prepaid request and returns catalog", async () => {
  let requestedUrl = "";
  let requestBody: Record<string, unknown> = {};
  const result = await requestDigiflazzReadOnly(
    "price_list",
    { username: "demo-user", apiKey: "demo-key" },
    async (input, init) => {
      requestedUrl = String(input);
      requestBody = JSON.parse(String(init?.body));
      return Response.json({ data: [{ buyer_sku_code: "SKU1", price: 10000 }] });
    },
  );
  if (requestedUrl !== "https://api.digiflazz.com/v1/price-list" ||
      requestBody.cmd !== "prepaid" || requestBody.username !== "demo-user" ||
      requestBody.sign !== digiflazzSignature("demo-user", "demo-key", "pricelist") ||
      !Array.isArray(result.data)) throw new Error("price list request contract mismatch");
});

Deno.test("balance adapter uses deposit command and depo signature", async () => {
  let requestBody: Record<string, unknown> = {};
  const result = await requestDigiflazzReadOnly(
    "balance",
    { username: "demo-user", apiKey: "demo-key" },
    async (_input, init) => {
      requestBody = JSON.parse(String(init?.body));
      return Response.json({ data: { deposit: 250000 } });
    },
  );
  if (requestBody.cmd !== "deposit" ||
      requestBody.sign !== digiflazzSignature("demo-user", "demo-key", "depo") ||
      !result.data) throw new Error("balance request contract mismatch");
});

Deno.test("adapter fails closed for missing credentials and malformed provider data", async () => {
  const cases: Array<() => Promise<unknown>> = [
    () => requestDigiflazzReadOnly("price_list", { username: "", apiKey: "" }, async () => Response.json({ data: [] })),
    () => requestDigiflazzReadOnly("price_list", { username: "u", apiKey: "k" }, async () => Response.json({ data: {} })),
    () => requestDigiflazzReadOnly("balance", { username: "u", apiKey: "k" }, async () => Response.json({ data: [] })),
    () => requestDigiflazzReadOnly("price_list", { username: "u", apiKey: "k" }, async () => new Response("not-json")),
    () => requestDigiflazzReadOnly("price_list", { username: "u", apiKey: "k" }, async () => new Response("", { status: 503 })),
    () => requestDigiflazzReadOnly("price_list", { username: "u", apiKey: "k" }, async () => { throw new Error("network"); }),
  ];
  for (const run of cases) {
    let rejected = false;
    try { await run(); } catch (error) {
      rejected = error instanceof DigiflazzProviderError;
    }
    if (!rejected) throw new Error("invalid provider response was accepted");
  }
});

Deno.test("signature is deterministic and credentials are not returned", () => {
  const signature = digiflazzSignature("user", "key", "pricelist");
  if (!/^[a-f0-9]{32}$/.test(signature) || signature.includes("key")) {
    throw new Error("signature contract mismatch");
  }
});

Deno.test("read-only endpoints use the configured fixed-IP proxy base URL", async () => {
  let requestedUrl = "";
  await requestDigiflazzReadOnly(
    "balance",
    { username: "demo-user", apiKey: "demo-key", baseUrl: "https://proxy.example.test/digiflazz/v1/" },
    async (input) => {
      requestedUrl = String(input);
      return Response.json({ data: { deposit: 123 } });
    },
  );
  if (requestedUrl !== "https://proxy.example.test/digiflazz/v1/cek-saldo") {
    throw new Error("configured proxy URL was not used");
  }
});
