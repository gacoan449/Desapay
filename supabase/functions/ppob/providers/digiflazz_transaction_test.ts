import { createHash } from "node:crypto";
import { lookupDigiflazzTransaction, submitDigiflazzTransaction } from "./digiflazz_transaction.ts";

const credentials = { username: "buyer", apiKey: "secret-test-only" };
const input = { buyerSkuCode: "SKU1", customerNo: "081234567890", refId: "dp-user123-req0001" };

Deno.test("submits one topup request with the legacy-compatible signature", async () => {
  let calls = 0;
  const result = await submitDigiflazzTransaction(credentials, input, async (url, init) => {
    calls++;
    if (url !== "https://api.digiflazz.com/v1/transaction" || init?.method !== "POST") {
      throw new Error("unexpected request");
    }
    const body = JSON.parse(String(init.body));
    const expected = createHash("md5").update(credentials.username + credentials.apiKey + input.refId).digest("hex");
    if (body.cmd !== "topup" || body.sign !== expected || body.ref_id !== input.refId) {
      throw new Error("provider contract mismatch");
    }
    return Response.json({ data: { status: "SUKSES", ref_id: input.refId, sn: "SN-1" } });
  });
  if (calls !== 1 || result.outcome !== "SUCCESS" || result.serialNumber !== "SN-1") {
    throw new Error("successful provider response not normalized");
  }
});

Deno.test("provider GAGAL is definitive failure; non-terminal is pending", async () => {
  const failed = await submitDigiflazzTransaction(credentials, input, async () =>
    Response.json({ data: { status: "GAGAL", message: "failed" } }));
  const pending = await submitDigiflazzTransaction(credentials, input, async () =>
    Response.json({ data: { status: "Pending" } }));
  if (failed.outcome !== "FAILED" || pending.outcome !== "PENDING") {
    throw new Error("provider status mapping failed");
  }
});

Deno.test("network, 5xx and malformed success bodies become UNKNOWN without retry", async () => {
  let calls = 0;
  const network = await submitDigiflazzTransaction(credentials, input, async () => {
    calls++;
    throw new Error("socket timeout");
  });
  const server = await submitDigiflazzTransaction(credentials, input, async () => {
    calls++;
    return new Response("gateway error", { status: 502 });
  });
  const malformed = await submitDigiflazzTransaction(credentials, input, async () => {
    calls++;
    return Response.json({ data: null });
  });
  if (calls !== 3 || network.outcome !== "UNKNOWN" ||
      server.outcome !== "UNKNOWN" || malformed.outcome !== "UNKNOWN") {
    throw new Error("ambiguous provider outcome must be UNKNOWN and never retried");
  }
});

Deno.test("HTTP 400 exposes safe Digiflazz RC and message without secrets", async () => {
  const result = await submitDigiflazzTransaction(
    { username: "buyer-name", apiKey: "private-api-key" },
    input,
    async () => Response.json({
      data: {
        rc: "45",
        message: "IP Anda tidak kami kenali untuk buyer-name",
        echoed_key: "private-api-key",
        customer_no: input.customerNo,
      },
    }, { status: 400 }),
  );
  if (result.outcome !== "FAILED" ||
      result.message !== "provider_http_400_rc_45: IP Anda tidak kami kenali untuk [redacted]" ||
      result.message.includes("private-api-key") ||
      result.message.includes(input.customerNo)) {
    throw new Error("safe provider HTTP diagnostic was not extracted/redacted");
  }
});

Deno.test("HTTP errors with non-JSON bodies do not expose arbitrary response text", async () => {
  const result = await submitDigiflazzTransaction(credentials, input, async () =>
    new Response("<html>gateway internals and secrets</html>", { status: 400 }));
  if (result.message !== "provider_http_400_no_safe_message") {
    throw new Error("untrusted non-JSON provider body was exposed");
  }
});

Deno.test("invalid input is rejected before any provider call", async () => {
  let called = false;
  let rejected = false;
  try {
    await submitDigiflazzTransaction(credentials, { ...input, refId: "bad" }, async () => {
      called = true;
      return Response.json({});
    });
  } catch {
    rejected = true;
  }
  if (!rejected || called) throw new Error("invalid input reached provider");
});


Deno.test("status lookup uses the status signature and never submits topup", async () => {
  let calls = 0;
  const result = await lookupDigiflazzTransaction(credentials, input, async (_url, init) => {
    calls++;
    const body = JSON.parse(String(init?.body));
    const expected = createHash("md5").update(credentials.username + credentials.apiKey + "status" + input.refId).digest("hex");
    if (body.cmd !== "status" || body.sign !== expected || body.ref_id !== input.refId) {
      throw new Error("status lookup contract mismatch");
    }
    return Response.json({ data: { status: "Pending", ref_id: input.refId } });
  });
  if (calls !== 1 || result.outcome !== "PENDING") throw new Error("status lookup failed");
});

Deno.test("status lookup transport failure stays UNKNOWN", async () => {
  const result = await lookupDigiflazzTransaction(credentials, input, async () => {
    throw new Error("network timeout");
  });
  if (result.outcome !== "UNKNOWN") throw new Error("status lookup uncertainty was lost");
});

Deno.test("configured proxy base URL is used for provider submission", async () => {
  let actualUrl = "";
  const result = await submitDigiflazzTransaction(
    { ...credentials, baseUrl: "https://fixed-ip-proxy.example.test/api/v1/" },
    input,
    async (url) => {
      actualUrl = String(url);
      return Response.json({ data: { status: "Pending" } });
    },
  );
  if (actualUrl !== "https://fixed-ip-proxy.example.test/api/v1/transaction" || result.outcome !== "PENDING") {
    throw new Error("configured Digiflazz proxy URL was not used");
  }
});


Deno.test("development test submissions explicitly include testing true", async () => {
  const captured: { body: Record<string, unknown> | null } = { body: null };
  const result = await submitDigiflazzTransaction(
    credentials,
    { ...input, refId: "dp-test-unique-0001" },
    async (_url, init) => {
      captured.body = JSON.parse(String(init?.body));
      return Response.json({ data: { status: "SUKSES", ref_id: "dp-test-unique-0001" } });
    },
    true,
  );
  if (captured.body?.testing !== true || result.outcome !== "SUCCESS") {
    throw new Error("development test flag was not sent");
  }
});

Deno.test("normal customer submissions never include testing flag", async () => {
  const captured: { body: Record<string, unknown> | null } = { body: null };
  await submitDigiflazzTransaction(credentials, input, async (_url, init) => {
    captured.body = JSON.parse(String(init?.body));
    return Response.json({ data: { status: "Pending" } });
  });
  if (captured.body && Object.hasOwn(captured.body, "testing")) {
    throw new Error("production purchase unexpectedly included testing flag");
  }
});
