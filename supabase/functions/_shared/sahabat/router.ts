export type ReasoningEffort = "none" | "low" | "medium" | "high" | string;
export type ReasoningMode = "none" | "thinking_budget" | "thinking_level";

export type ReasoningConfig =
  | { mode: "none" }
  | { mode: "thinking_budget"; thinkingBudget: number }
  | { mode: "thinking_level"; thinkingLevel: "low" | "medium" | "high" };

export interface ModelHealthRow {
  model_id: string;
  state?: "closed" | "open" | "half_open" | string;
  circuit_state?: "closed" | "open" | "half_open" | string;
  cooldown_until?: string | null;
}

const MODEL_ID_RE = /^[a-z0-9][a-z0-9._-]{2,79}$/i;

export function isValidModelId(modelId: string): boolean {
  const clean = (modelId ?? "").trim();
  return MODEL_ID_RE.test(clean);
}

export function sanitizeModelId(modelId: string): string {
  const clean = (modelId ?? "").trim().slice(0, 80);
  return isValidModelId(clean) ? clean : "";
}

const THINKING_BUDGET_MAP: Record<string, number> = {
  none: 0,
  minimal: 0,
  low: 1024,
  medium: 4096,
  high: 8192,
};

function normalizeLevel(effort: ReasoningEffort): "low" | "medium" | "high" {
  const normalized = effort.toLowerCase();
  if (normalized === "minimal" || normalized === "low") {
    return "low";
  }
  if (normalized === "high") {
    return "high";
  }
  return "medium";
}

function normalizeBudget(effort: ReasoningEffort): number {
  const normalized = effort.toLowerCase();
  return THINKING_BUDGET_MAP[normalized] ?? THINKING_BUDGET_MAP.medium;
}

export function resolveReasoningConfig(
  modelId: string,
  effort: ReasoningEffort,
  registryMode?: ReasoningMode | null,
): ReasoningConfig {
  const normalizedModel = (modelId ?? "").trim().toLowerCase();
  const normalizedEffort = (effort ?? "medium").trim().toLowerCase();

  if (normalizedEffort === "none" || normalizedModel.startsWith("gemma-")) {
    return { mode: "none" };
  }

  if (registryMode === "none") {
    return { mode: "none" };
  }
  if (registryMode === "thinking_budget") {
    return {
      mode: "thinking_budget",
      thinkingBudget: normalizeBudget(normalizedEffort),
    };
  }
  if (registryMode === "thinking_level") {
    return {
      mode: "thinking_level",
      thinkingLevel: normalizeLevel(normalizedEffort),
    };
  }

  if (/^gemini-2\.5/.test(normalizedModel)) {
    return {
      mode: "thinking_budget",
      thinkingBudget: normalizeBudget(normalizedEffort),
    };
  }

  if (/^gemini-(3|4|helium|hydrogen|neon|argon|carbon)/.test(normalizedModel)) {
    return {
      mode: "thinking_level",
      thinkingLevel: normalizeLevel(normalizedEffort),
    };
  }

  return { mode: "none" };
}

export function toGeminiThinkingConfig(
  modelId: string,
  effort: ReasoningEffort,
  registryMode?: ReasoningMode | null,
): Record<string, unknown> {
  const reasoning = resolveReasoningConfig(modelId, effort, registryMode);
  if (reasoning.mode === "thinking_budget") {
    return { thinkingConfig: { thinkingBudget: reasoning.thinkingBudget } };
  }
  if (reasoning.mode === "thinking_level") {
    return { thinkingConfig: { thinkingLevel: reasoning.thinkingLevel.toUpperCase() } };
  }
  return {};
}

export function isModelHealthy(
  modelId: string,
  healthRows: readonly ModelHealthRow[],
  nowMs = Date.now(),
): boolean {
  const row = healthRows.find((item) => item.model_id === modelId);
  if (!row) {
    return true;
  }
  const state = row.state ?? row.circuit_state ?? "closed";
  if (state === "closed" || state === "half_open") {
    return true;
  }
  if (state === "open") {
    if (!row.cooldown_until) {
      return false;
    }
    const cooldownMs = Date.parse(row.cooldown_until);
    return Number.isFinite(cooldownMs) && cooldownMs <= nowMs;
  }
  return true;
}
