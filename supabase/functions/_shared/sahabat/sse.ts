const THINK_BLOCK_RE = /<think>[\s\S]*?<\/think>/gi;
const THOUGHT_BLOCK_RE = /<thought>[\s\S]*?<\/thought>/gi;
const LEADING_ROLE_RE = /^(?:model|assistant)\s*:\s*/i;

export function sanitizeAssistantText(text: string): string {
  if (!text) return "";
  return text
    .replace(THINK_BLOCK_RE, "")
    .replace(THOUGHT_BLOCK_RE, "")
    .trimStart()
    .replace(LEADING_ROLE_RE, "");
}

export function createSseHeartbeat(
  controller: ReadableStreamDefaultController<Uint8Array>,
  encoder: TextEncoder,
  intervalMs = 15_000,
): () => void {
  const payload = encoder.encode(": ping\n\n");
  let stopped = false;

  const timer = setInterval(() => {
    if (stopped) return;
    try {
      controller.enqueue(payload);
    } catch {
      stopped = true;
      clearInterval(timer);
    }
  }, intervalMs);

  return () => {
    if (stopped) return;
    stopped = true;
    clearInterval(timer);
  };
}
