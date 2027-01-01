const THINK_BLOCK_RE = /<think>[\s\S]*?<\/think>/gi;
const THOUGHT_BLOCK_RE = /<thought>[\s\S]*?<\/thought>/gi;
const LEADING_ROLE_RE = /^(?:model|assistant)\s*:\s*/i;

const OPEN_TAGS = ["<think>", "<thought>"] as const;

export function sanitizeAssistantText(text: string): string {
  if (!text) return "";
  return text
    .replace(THINK_BLOCK_RE, "")
    .replace(THOUGHT_BLOCK_RE, "")
    .trimStart()
    .replace(LEADING_ROLE_RE, "");
}

/**
 * Stateful streaming sanitizer that strips <think>...</think>,
 * <thought>...</thought>, and leading "model:" / "assistant:" prefixes
 * even when tags are split across multiple SSE delta chunks.
 */
export function createStreamSanitizer() {
  let pending = "";
  let inTag: "think" | "thought" | null = null;
  let emittedAny = false;

  const findPartialPrefixLength = (text: string, tags: readonly string[]): number => {
    const lower = text.toLowerCase();
    let maxLen = 0;
    for (const tag of tags) {
      const upper = Math.min(tag.length - 1, lower.length);
      for (let len = 1; len <= upper; len++) {
        if (tag.startsWith(lower.slice(lower.length - len))) {
          if (len > maxLen) maxLen = len;
        }
      }
    }
    return maxLen;
  };

  return {
    push(chunk: string): string {
      if (!chunk) return "";
      pending += chunk;
      let output = "";

      while (pending.length > 0) {
        if (inTag) {
          const closeTag = inTag === "think" ? "</think>" : "</thought>";
          const idx = pending.toLowerCase().indexOf(closeTag);
          if (idx >= 0) {
            pending = pending.slice(idx + closeTag.length);
            inTag = null;
            continue;
          }
          // Keep tail in case closing tag is split across chunks
          const hold = findPartialPrefixLength(pending, [closeTag]);
          pending = hold > 0 ? pending.slice(pending.length - hold) : "";
          break;
        }

        const lower = pending.toLowerCase();
        const thinkIdx = lower.indexOf("<think>");
        const thoughtIdx = lower.indexOf("<thought>");
        let nextIdx = -1;
        let nextTag: "think" | "thought" | null = null;

        if (thinkIdx >= 0 && (thoughtIdx < 0 || thinkIdx < thoughtIdx)) {
          nextIdx = thinkIdx;
          nextTag = "think";
        } else if (thoughtIdx >= 0) {
          nextIdx = thoughtIdx;
          nextTag = "thought";
        }

        if (nextIdx >= 0 && nextTag) {
          output += pending.slice(0, nextIdx);
          pending = pending.slice(nextIdx + (nextTag === "think" ? 7 : 9));
          inTag = nextTag;
          continue;
        }

        const hold = findPartialPrefixLength(pending, OPEN_TAGS);
        if (hold > 0) {
          output += pending.slice(0, pending.length - hold);
          pending = pending.slice(pending.length - hold);
        } else {
          output += pending;
          pending = "";
        }
        break;
      }

      if (!emittedAny && output.length > 0) {
        // Hold briefly if output could be a partial role prefix like "ass" or "mode"
        const trimmedStart = output.trimStart();
        if (
          trimmedStart.length < 12 &&
          ("assistant:".startsWith(trimmedStart.toLowerCase()) ||
            "model:".startsWith(trimmedStart.toLowerCase()))
        ) {
          pending = output + pending;
          return "";
        }
        output = output.trimStart().replace(LEADING_ROLE_RE, "");
        if (output.length > 0) emittedAny = true;
      }
      return output;
    },

    flush(): string {
      if (inTag) {
        pending = "";
        inTag = null;
        return "";
      }
      let out = pending;
      pending = "";
      if (!emittedAny && out) {
        out = out.trimStart().replace(LEADING_ROLE_RE, "");
        if (out) emittedAny = true;
      }
      return out;
    },
  };
}

/**
 * Extracts data payload from an SSE event block while preserving
 * meaningful leading whitespace (e.g. code indentation).
 */
export function extractSseData(eventBlock: string): string {
  const lines = eventBlock.split(/\r?\n/);
  const dataLines: string[] = [];
  for (const line of lines) {
    if (line.startsWith("data:")) {
      const afterColon = line.slice(5);
      dataLines.push(afterColon.startsWith(" ") ? afterColon.slice(1) : afterColon);
    }
  }
  return dataLines.join("\n");
}

export function sseV2Aliases(event: string, payload: unknown): Array<{ event: string; payload: unknown }> {
  if (event === "delta") return [{ event: "text_delta", payload }];
  if (event === "thought_summary") return [{ event: "reasoning_summary", payload }];
  if (event === "tool_step") {
    const status = payload && typeof payload === "object"
      ? String((payload as Record<string, unknown>).status ?? "") : "";
    const aliases: Array<{ event: string; payload: unknown }> = [{ event: "tool_status", payload }];
    if (status === "running") aliases.push({ event: "tool_start", payload });
    if (status === "done" || status === "error" || status === "skipped") aliases.push({ event: "tool_result", payload });
    return aliases;
  }
  return [];
}

export function resolveSseTerminalEvent(
  terminalSent: boolean,
  clientDisconnected: boolean,
  error?: unknown,
  serverAborted = false,
): { event: "done" | "error"; payload: Record<string, unknown> } | null {
  if (terminalSent || clientDisconnected) return null;
  if (error !== undefined || serverAborted) return {
    event: "error",
    payload: { error: "stream_failed", message: error instanceof Error ? error.message : "stream_failed" },
  };
  return { event: "done", payload: { status: "completed", compatibility: "legacy_terminal_fallback" } };
}

export function createSseTerminalEmitter(
  write: (event: "done" | "error", payload: Record<string, unknown>) => void,
) {
  let sent = false;
  return {
    emit(event: "done" | "error", payload: Record<string, unknown>): boolean {
      if (sent) return false;
      sent = true;
      try { write(event, payload); } catch { /* stream may already be closed */ }
      return true;
    },
    get sent(): boolean { return sent; },
  };
}

export function formatSseEvent(
  encoder: TextEncoder,
  event: string,
  payload: unknown,
  seq?: number,
): Uint8Array {
  const idLine = typeof seq === "number" ? `id: ${seq}\n` : "";
  // Additive protocol metadata: event name and all legacy payload fields stay intact.
  const versioned = payload && typeof payload === "object" && !Array.isArray(payload)
    ? { ...(payload as Record<string, unknown>), schema_version: 2, event_version: 2 }
    : { data: payload, schema_version: 2, event_version: 2 };
  return encoder.encode(`${idLine}event: ${event}\ndata: ${JSON.stringify(versioned)}\n\n`);
}

export function createSseHeartbeat(
  controller: ReadableStreamDefaultController<Uint8Array>,
  encoder: TextEncoder,
  intervalMs = 15_000,
): () => void {
  const payload = encoder.encode(`: ping\nevent: heartbeat\ndata: {"schema_version":2,"event_version":2,"ts":${Date.now()}}\n\n`);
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
