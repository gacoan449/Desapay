export type ToolProvider = "github" | "google_drive" | "google_calendar" | "google_gmail" | "supabase";

export type ToolRiskLevel = "read" | "write" | "dispatch";

export interface ToolTarget {
  repo?: string;
  path?: string;
  branch?: string;
  service?: string;
  query?: string;
  prNumber?: number;
  workflow?: string;
  messageId?: string;
}

export interface ToolStepTrace {
  id?: string;
  title?: string;
  status?: "running" | "done" | "error" | "awaiting_approval" | "skipped";
  elapsedMs?: number;
  tool: string;
  provider?: ToolProvider;
  target?: ToolTarget;
  ok: boolean;
  summary: string;
  code?: string;
  message?: string;
  hint?: string;
  bytesReturned?: number;
  truncated?: boolean;
}

export interface PluginToolDefinition {
  name: string;
  provider: ToolProvider;
  riskLevel: ToolRiskLevel;
  description: string;
  parameters: Record<string, unknown>;
}

export interface ToolSelectionContext {
  activeRepo?: string;
  codingMode?: boolean;
  googleConnected?: boolean;
  allowWriteTools?: boolean;
  historyTexts?: string[];
}
