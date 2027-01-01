export type ToolProvider = "github" | "google_drive" | "google_calendar" | "google_gmail" | "supabase" | "web_search";

export type ToolRiskLevel = "read" | "write" | "dispatch";
export type ToolExecutor = "github-executor" | "google-executor" | "supabase-user-connector" | "web-search";
export type ToolCancellation = "abort_signal" | "timeout_only" | "none";

export interface ToolRetryPolicy {
  maxRetries: number;
  retryOn: string[];
}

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
  description: string;
  parameters: Record<string, unknown>;
  capability: string;
  oauthScopes: string[];
  streaming: boolean;
  cancellation: ToolCancellation;
  riskLevel: ToolRiskLevel;
  executor: ToolExecutor;
  retryPolicy: ToolRetryPolicy;
  /** false keeps legacy executor-only tools out of model declarations. */
  modelVisible?: boolean;
}

export interface ToolProviderAccess {
  connected: boolean;
  enabled: boolean;
  accountOwned: boolean;
  scopes: string[];
  requiredScopes: string[];
  allowMutations: boolean;
  unavailableReason?: string;
  verificationStatus?: "connected" | "not_connected" | "disabled" | "verification_failed" | "reauthorization_required" | "project_not_selected";
  scopeVerified?: boolean;
  /** Selected project from the authenticated connector, never model-supplied. */
  projectRef?: string;
}

export type ToolProviderAccessMap = Partial<Record<ToolProvider, ToolProviderAccess>>;

export interface ToolSelectionContext {
  providerAccess?: ToolProviderAccessMap;
  allowWriteTools?: boolean;
}
