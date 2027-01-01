import { assertEquals } from "jsr:@std/assert@1";
import { isMissingMemorySchema, MAX_USER_MEMORIES, validateUserMemory } from "./memory.ts";

Deno.test("memory validation bounds keys and content and rejects credential-like data", () => {
  assertEquals(validateUserMemory({ key: "preferensi", content: "Gunakan bahasa Indonesia santai." }), {
    key: "preferensi", content: "Gunakan bahasa Indonesia santai.",
  });
  assertEquals(validateUserMemory({ key: "pin", content: "PIN saya 123456" }), null);
  assertEquals(validateUserMemory({ key: "token", content: "Bearer abc.def.ghi" }), null);
  assertEquals(validateUserMemory({ key: "x".repeat(65), content: "ok" }), null);
  assertEquals(validateUserMemory({ key: "ok", content: "x".repeat(501) }), null);
  assertEquals(validateUserMemory({ key: "ok", content: " " }), null);
});

Deno.test("memory count is capped and missing schema is recognized for graceful fallback", () => {
  assertEquals(MAX_USER_MEMORIES, 30);
  assertEquals(isMissingMemorySchema({ code: "42P01", message: "relation missing" }), true);
  assertEquals(isMissingMemorySchema({ code: "PGRST205", message: "table not found" }), true);
  assertEquals(isMissingMemorySchema({ code: "42501", message: "permission denied" }), false);
});
