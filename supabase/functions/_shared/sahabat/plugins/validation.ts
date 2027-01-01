export interface JsonSchemaValidationIssue {
  path: string;
  message: string;
}

function matchesType(value: unknown, type: string): boolean {
  switch (type) {
    case "object": return value !== null && typeof value === "object" && !Array.isArray(value);
    case "array": return Array.isArray(value);
    case "string": return typeof value === "string";
    case "integer": return typeof value === "number" && Number.isInteger(value);
    case "number": return typeof value === "number" && Number.isFinite(value);
    case "boolean": return typeof value === "boolean";
    case "null": return value === null;
    default: return true;
  }
}

function equalJson(left: unknown, right: unknown): boolean {
  return JSON.stringify(left) === JSON.stringify(right);
}

export function validateJsonSchema(
  value: unknown,
  schema: Record<string, unknown>,
  path = "$",
  maxIssues = 12,
): JsonSchemaValidationIssue[] {
  const issues: JsonSchemaValidationIssue[] = [];
  const visit = (candidate: unknown, rule: Record<string, unknown>, at: string, depth: number): void => {
    if (issues.length >= maxIssues) return;
    if (depth > 12) {
      issues.push({ path: at, message: "maximum_schema_depth_exceeded" });
      return;
    }
    const type = rule.type;
    if (typeof type === "string" && !matchesType(candidate, type)) {
      issues.push({ path: at, message: "expected_" + type });
      return;
    }
    if (Array.isArray(rule.enum) && !rule.enum.some((item) => equalJson(item, candidate))) {
      issues.push({ path: at, message: "value_not_in_enum" });
    }
    if (typeof candidate === "string") {
      if (typeof rule.minLength === "number" && candidate.length < rule.minLength) {
        issues.push({ path: at, message: "string_too_short" });
      }
      if (typeof rule.maxLength === "number" && candidate.length > rule.maxLength) {
        issues.push({ path: at, message: "string_too_long" });
      }
    }
    if (typeof candidate === "number") {
      if (typeof rule.minimum === "number" && candidate < rule.minimum) {
        issues.push({ path: at, message: "number_below_minimum" });
      }
      if (typeof rule.maximum === "number" && candidate > rule.maximum) {
        issues.push({ path: at, message: "number_above_maximum" });
      }
    }
    if (Array.isArray(candidate)) {
      if (typeof rule.minItems === "number" && candidate.length < rule.minItems) {
        issues.push({ path: at, message: "array_too_short" });
      }
      if (typeof rule.maxItems === "number" && candidate.length > rule.maxItems) {
        issues.push({ path: at, message: "array_too_long" });
      }
      if (rule.items && typeof rule.items === "object" && !Array.isArray(rule.items)) {
        candidate.forEach((item, index) => {
          if (issues.length < maxIssues) {
            visit(item, rule.items as Record<string, unknown>, at + "[" + index + "]", depth + 1);
          }
        });
      }
    }
    if (candidate && typeof candidate === "object" && !Array.isArray(candidate)) {
      const record = candidate as Record<string, unknown>;
      const properties = rule.properties && typeof rule.properties === "object" && !Array.isArray(rule.properties)
        ? rule.properties as Record<string, unknown>
        : {};
      const required = Array.isArray(rule.required) ? rule.required : [];
      for (const key of required) {
        if (typeof key === "string" && !Object.hasOwn(record, key)) {
          issues.push({ path: at, message: "missing_required_property:" + key });
          if (issues.length >= maxIssues) return;
        }
      }
      for (const [key, child] of Object.entries(record)) {
        if (!Object.hasOwn(properties, key)) {
          if (rule.additionalProperties === false) {
            issues.push({ path: at + "." + key, message: "additional_property_not_allowed" });
          }
        } else if (child && properties[key] && typeof properties[key] === "object" &&
          !Array.isArray(properties[key]) && issues.length < maxIssues) {
          visit(child, properties[key] as Record<string, unknown>, at + "." + key, depth + 1);
        } else if (properties[key] && typeof properties[key] === "object" &&
          !Array.isArray(properties[key]) && issues.length < maxIssues) {
          visit(child, properties[key] as Record<string, unknown>, at + "." + key, depth + 1);
        }
        if (issues.length >= maxIssues) return;
      }
    }
  };
  visit(value, schema, path, 0);
  return issues;
}

export function validatePluginArguments(
  schema: Record<string, unknown>,
  args: unknown,
): { valid: boolean; issues: JsonSchemaValidationIssue[] } {
  const issues = validateJsonSchema(args, schema);
  return { valid: issues.length === 0, issues };
}

export async function executeValidatedPluginCall<T>(
  schema: Record<string, unknown>, args: unknown, executor: () => Promise<T>,
): Promise<{ valid: false; issues: JsonSchemaValidationIssue[] } | { valid: true; result: T }> {
  const validation = validatePluginArguments(schema, args);
  if (!validation.valid) return { valid: false, issues: validation.issues };
  return { valid: true, result: await executor() };
}
