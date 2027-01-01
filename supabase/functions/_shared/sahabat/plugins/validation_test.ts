import { assertEquals } from "jsr:@std/assert@1";
import { executeValidatedPluginCall, validatePluginArguments, validateJsonSchema } from "./validation.ts";
import { getPluginTool } from "./registry.ts";

Deno.test("validator accepts valid tool arguments and rejects missing, typed, and extra properties", () => {
  const schema = getPluginTool("github_read_file")!.parameters;
  assertEquals(validatePluginArguments(schema, { repo: "owner/repo", path: "README.md" }).valid, true);
  const invalid = validatePluginArguments(schema, { repo: "owner/repo", path: 7, extra: true });
  assertEquals(invalid.valid, false);
  assertEquals(invalid.issues.some((issue) => issue.message === "expected_string"), true);
  assertEquals(invalid.issues.some((issue) => issue.message === "additional_property_not_allowed"), true);
  assertEquals(validatePluginArguments(schema, { repo: "owner/repo" }).issues
    .some((issue) => issue.message === "missing_required_property:path"), true);
});

Deno.test("validator recursively checks nested bundle files and bounds", () => {
  const schema = getPluginTool("github_submit_pr_bundle")!.parameters;
  const valid = {
    repo: "owner/repo", head: "ai/fix", title: "Fix", files: [{ path: "README.md", content: "ok" }],
  };
  assertEquals(validateJsonSchema(valid, schema).length, 0);
  const invalid = {
    ...valid,
    files: [{ path: "../bad", content: "", unwanted: true }],
  };
  const issues = validateJsonSchema(invalid, schema);
  assertEquals(issues.some((issue) => issue.path === "$.files[0].unwanted"), true);
  assertEquals(issues.some((issue) => issue.path === "$.files[0].content"), true);
});

Deno.test("validator returns bounded structured issues rather than throwing for hostile values", () => {
  const issues = validateJsonSchema(
    { values: Array.from({ length: 40 }, (_, index) => index) },
    { type: "object", properties: { values: { type: "array", items: { type: "string" } } }, additionalProperties: false },
  );
  assertEquals(issues.length <= 12, true);
  assertEquals(issues.length > 0, true);
});

Deno.test("wrong types, missing fields, and malformed JSON never call the executor", async () => {
  const schema = getPluginTool("github_read_file")!.parameters;
  const writeSchema = getPluginTool("github_create_or_update_file")!.parameters;
  assertEquals(validatePluginArguments(writeSchema, {
    repo: "owner/repo", path: "README.md", content: "x", message: "update",
  }).valid, false);
  let executorCalls = 0;
  const executor = async () => { executorCalls++; return { ok: true }; };
  for (const args of [{ repo: "owner/repo", path: 7 }, { repo: "owner/repo" }, "{invalid-json"]) {
    const result = await executeValidatedPluginCall(schema, args, executor);
    assertEquals(result.valid, false);
  }
  assertEquals(executorCalls, 0);
});
