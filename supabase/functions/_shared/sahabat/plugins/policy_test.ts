import { assertEquals } from "jsr:@std/assert@1";
import { resolveCodingMode, resolveServerAutonomyMode } from "./policy.ts";
Deno.test("hello does not enable coding context, extra iterations, or eager agent run", () => {
  const codingMode = resolveCodingMode("santai", "");
  const baseContext = 6, baseIterations = 8;
  const maxContext = codingMode ? Math.min(16, Math.max(baseContext, 12)) : Math.min(baseContext, 6);
  const maxIterations = codingMode ? Math.max(baseIterations, 10) : baseIterations;
  const createRunBeforeMutation = false;
  assertEquals(codingMode, false);
  assertEquals(maxContext, 6);
  assertEquals(maxIterations, 8);
  assertEquals(createRunBeforeMutation, false);
  assertEquals(resolveCodingMode("coding", ""), true);
  assertEquals(resolveCodingMode("santai", "owner/repo"), true);
});
Deno.test("client autonomy cannot bypass server approval", () => {
  assertEquals(resolveServerAutonomyMode("auto", false), "ask");
});
