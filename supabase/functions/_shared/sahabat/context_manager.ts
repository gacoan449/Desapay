export type ContextMessage = { role: string; content?: string; parts?: Array<{ text?: string }> };
export type ContextStrategy = "sliding_token_budget" | "rolling_summary" | "full_history";

export function estimateContextTokens(value: string): number {
  return Math.max(1, Math.ceil(value.length / 4));
}

function messageText(message: ContextMessage): string {
  return typeof message.content === "string"
    ? message.content
    : (message.parts ?? []).map((part) => part.text ?? "").join("");
}

function slidingWindow<T extends ContextMessage>(history: readonly T[], maxTokens: number, maxMessages: number): T[] {
  const result: T[] = [];
  let used = 0;
  for (let i = history.length - 1; i >= 0 && result.length < maxMessages; i--) {
    const item = history[i];
    const cost = estimateContextTokens(messageText(item));
    if (used + cost > maxTokens && result.length > 0) break;
    if (cost > maxTokens) continue;
    result.unshift(item);
    used += cost;
  }
  return result;
}

export async function buildContextWindow<T extends ContextMessage>(input: {
  history: readonly T[];
  maxTokens: number;
  maxMessages: number;
  strategy: ContextStrategy;
  summarize?: (olderMessages: readonly T[]) => Promise<string>;
  summaryTimeoutMs?: number;
}): Promise<{ messages: T[]; rollingSummary: string; summarized: boolean; fallback: boolean }> {
  const maxTokens = Math.max(1, Math.floor(input.maxTokens));
  const maxMessages = Math.max(1, Math.min(60, Math.floor(input.maxMessages)));
  const history = [...input.history];
  const total = history.reduce((sum, item) => sum + estimateContextTokens(messageText(item)), 0);
  if (input.strategy === "full_history" && total <= maxTokens && history.length <= maxMessages) {
    return { messages: history, rollingSummary: "", summarized: false, fallback: false };
  }
  const shouldSummarize = input.strategy === "rolling_summary" &&
    (total > Math.floor(maxTokens * 0.7) || history.length > maxMessages);
  if (shouldSummarize && input.summarize && history.length > 1) {
    const recent = history.slice(-maxMessages);
    const older = history.slice(0, -maxMessages);
    try {
      let timeoutId: ReturnType<typeof setTimeout> | undefined;
      const timeout = new Promise<never>((_resolve, reject) => {
        timeoutId = setTimeout(() => reject(new DOMException("rolling summary timeout", "TimeoutError")),
          Math.max(250, Math.min(input.summaryTimeoutMs ?? 4000, 8000)));
      });
      let summary = "";
      try {
        summary = (await Promise.race([input.summarize(older), timeout])).trim().slice(0, Math.floor(maxTokens * 2));
      } finally {
        if (timeoutId !== undefined) clearTimeout(timeoutId);
      }
      if (summary) {
        const summaryBudget = Math.min(Math.floor(maxTokens * 0.25), estimateContextTokens(summary));
        const messages = slidingWindow(recent, Math.max(1, maxTokens - summaryBudget), maxMessages);
        return { messages, rollingSummary: summary, summarized: true, fallback: false };
      }
    } catch {
      // Summary is optional: the deterministic sliding window remains available.
    }
  }
  return {
    messages: slidingWindow(history, maxTokens, maxMessages),
    rollingSummary: "",
    summarized: false,
    fallback: shouldSummarize,
  };
}
