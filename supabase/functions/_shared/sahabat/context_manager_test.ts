import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { buildContextWindow } from "./context_manager.ts";

Deno.test("rolling summary condenses older Indonesian conversation while preserving source history", async () => {
  const history = Array.from({ length: 12 }, (_, i) => ({
    role: i % 2 ? "model" : "user",
    parts: [{ text: i % 2 ? `Jawaban lama nomor ${i} tentang DesaPay.` : `Pertanyaan pengguna nomor ${i} terkait transaksi DesaPay.` }],
  }));
  const original = structuredClone(history);
  const result = await buildContextWindow({
    history, maxTokens: 160, maxMessages: 4, strategy: "rolling_summary",
    summarize: async (older) => `Ringkasan percakapan lama: ${older.length} pesan membahas transaksi DesaPay dan kendala pengguna.`,
  });
  assertEquals(history, original, "full source history must remain unchanged");
  assertEquals(result.summarized, true);
  assertStringIncludes(result.rollingSummary, "transaksi DesaPay");
  assertEquals(result.messages.length <= 4, true);
});

Deno.test("rolling summary timeout falls back to bounded sliding window without throwing", async () => {
  const history = Array.from({ length: 10 }, (_, i) => ({ role: "user", content: `Percakapan bahasa Indonesia nomor ${i} ${"x".repeat(200)}` }));
  const result = await buildContextWindow({
    history, maxTokens: 100, maxMessages: 3, strategy: "rolling_summary", summaryTimeoutMs: 250,
    summarize: async () => new Promise<string>(() => {}),
  });
  assertEquals(result.fallback, true);
  assertEquals(result.summarized, false);
  assertEquals(result.messages.length <= 3, true);
});

Deno.test("full history is retained when it fits the effective token and message limits", async () => {
  const history = [{ role: "user", content: "Halo" }, { role: "model", content: "Hai" }];
  const result = await buildContextWindow({ history, maxTokens: 64, maxMessages: 6, strategy: "full_history" });
  assertEquals(result.messages.length, 2);
});
