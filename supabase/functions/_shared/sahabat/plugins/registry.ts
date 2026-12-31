import type {
  PluginToolDefinition,
  ToolProvider,
  ToolSelectionContext,
  ToolTarget,
} from "./types.ts";

const DEFAULT_MAX_TOOL_JSON_CHARS = 48_000;

function cleanStr(v: unknown, max = 160): string {
  return typeof v === "string" ? v.trim().slice(0, max) : "";
}

export const ALL_PLUGIN_TOOLS: readonly PluginToolDefinition[] = [
  // GitHub (read)
  {
    name: "github_list_repos",
    provider: "github",
    riskLevel: "read",
    description: "List GitHub repositories accessible to the connected user.",
    parameters: {
      type: "OBJECT",
      properties: { visibility: { type: "STRING" }, per_page: { type: "INTEGER" } },
    },
  },
  {
    name: "github_list_files",
    provider: "github",
    riskLevel: "read",
    description: "List exact file and folder paths in a repository. Omit path to list root. Always use this before reading files.",
    parameters: {
      type: "OBJECT",
      properties: { repo: { type: "STRING" }, path: { type: "STRING" }, ref: { type: "STRING" } },
      required: ["repo"],
    },
  },
  {
    name: "github_read_file",
    provider: "github",
    riskLevel: "read",
    description: "Read a UTF-8 repository file using its exact path.",
    parameters: {
      type: "OBJECT",
      properties: { repo: { type: "STRING" }, path: { type: "STRING" }, ref: { type: "STRING" } },
      required: ["repo", "path"],
    },
  },
  // GitHub (write / dispatch)
  {
    name: "github_create_or_update_file",
    provider: "github",
    riskLevel: "write",
    description: "Create or update a UTF-8 file on a NON-protected branch (never main/master).",
    parameters: {
      type: "OBJECT",
      properties: {
        repo: { type: "STRING" },
        path: { type: "STRING" },
        content: { type: "STRING" },
        message: { type: "STRING" },
        branch: { type: "STRING" },
      },
      required: ["repo", "path", "content", "message", "branch"],
    },
  },
  {
    name: "github_create_branch",
    provider: "github",
    riskLevel: "write",
    description: "Create a new branch (e.g. ai/topic) from an existing base branch.",
    parameters: {
      type: "OBJECT",
      properties: { repo: { type: "STRING" }, branch: { type: "STRING" }, base: { type: "STRING" } },
      required: ["repo", "branch"],
    },
  },
  {
    name: "github_create_pr",
    provider: "github",
    riskLevel: "write",
    description: "Create a pull request from head branch to base branch.",
    parameters: {
      type: "OBJECT",
      properties: {
        repo: { type: "STRING" },
        title: { type: "STRING" },
        body: { type: "STRING" },
        head: { type: "STRING" },
        base: { type: "STRING" },
      },
      required: ["repo", "title", "head", "base"],
    },
  },
  {
    name: "github_submit_pr_bundle",
    provider: "github",
    riskLevel: "write",
    description: "Submit a single approval bundle to idempotently create a non-protected branch (ai/*) if missing, commit/update one or more UTF-8 files, and open a pull request if none exists yet.",
    parameters: {
      type: "OBJECT",
      properties: {
        repo: { type: "STRING" },
        base: { type: "STRING" },
        head: { type: "STRING" },
        title: { type: "STRING" },
        body: { type: "STRING" },
        files: {
          type: "ARRAY",
          items: {
            type: "OBJECT",
            properties: {
              path: { type: "STRING" },
              content: { type: "STRING" },
              message: { type: "STRING" },
            },
            required: ["path", "content"],
          },
        },
      },
      required: ["repo", "head", "title", "files"],
    },
  },
  {
    name: "github_trigger_workflow",
    provider: "github",
    riskLevel: "dispatch",
    description: "Dispatch a GitHub Actions workflow.",
    parameters: {
      type: "OBJECT",
      properties: {
        repo: { type: "STRING" },
        workflow: { type: "STRING" },
        ref: { type: "STRING" },
        inputs: { type: "OBJECT" },
      },
      required: ["repo", "workflow", "ref"],
    },
  },
  // Google Workspace (read)
  {
    name: "google_drive_list_files",
    provider: "google_drive",
    riskLevel: "read",
    description: "Search or list files in the connected Google Drive.",
    parameters: { type: "OBJECT", properties: { query: { type: "STRING" } } },
  },
  {
    name: "google_calendar_list_events",
    provider: "google_calendar",
    riskLevel: "read",
    description: "List upcoming events in the connected Google Calendar.",
    parameters: { type: "OBJECT", properties: {} },
  },
  {
    name: "google_gmail_list_messages",
    provider: "google_gmail",
    riskLevel: "read",
    description: "Search email messages in the connected Gmail account.",
    parameters: { type: "OBJECT", properties: { query: { type: "STRING" } } },
  },
  {
    name: "google_gmail_get_message",
    provider: "google_gmail",
    riskLevel: "read",
    description: "Read one email from the connected Gmail account by message ID.",
    parameters: { type: "OBJECT", properties: { messageId: { type: "STRING" } }, required: ["messageId"] },
  },
  // Supabase User Connector (read)
  {
    name: "supabase_list_tables",
    provider: "supabase",
    riskLevel: "read",
    description: "List tables and columns in the user-connected Supabase project (read-only).",
    parameters: { type: "OBJECT", properties: {} },
  },
  {
    name: "supabase_read_sql",
    provider: "supabase",
    riskLevel: "read",
    description: "Execute a read-only SELECT query in the user-connected Supabase project. Max 200 rows; no writes.",
    parameters: { type: "OBJECT", properties: { query: { type: "STRING" } }, required: ["query"] },
  },
];

export const MUTATING_TOOL_NAMES = new Set(
  ALL_PLUGIN_TOOLS.filter((t) => t.riskLevel !== "read").map((t) => t.name),
);

export function getPluginTool(name: string): PluginToolDefinition | undefined {
  return ALL_PLUGIN_TOOLS.find((t) => t.name === name);
}

export function asksForGithub(input: string): boolean {
  const value = input.toLowerCase().replace(/\s+/g, " ").trim();
  if (/\b(bukan|jangan|tidak|nggak|enggak|tanpa|never|not)\b.{0,55}\b(github|repo|repository)\b/.test(value)) {
    return false;
  }
  return (
    /\b(github|repo|reponya|repository|branch|pull request|workflow|commit|push|merge)\b/.test(value) &&
    /\b(daftar|tampilkan|lihat|buka|cek|periksa|cari|baca|ambil|unduh|download|buat|ubah|edit|perbarui|hapus|commit|push|merge|perbaiki|deploy|jalankan|repo|reponya|repository|github)\b/.test(value)
  ) || /\b(daftar|tampilkan|lihat|buka|cek|periksa|cari|baca|ambil|buat|ubah|edit|perbarui|hapus|perbaiki|deploy)\b.{0,80}\b(github|repo|repository|branch|pull request|workflow)\b/.test(value);
}

export function asksForGithubWrite(input: string): boolean {
  const value = input.toLowerCase().replace(/\s+/g, " ").trim();
  if (/\b(bukan|jangan|tidak|nggak|enggak|tanpa|never|not)\b.{0,55}\b(ubah|edit|perbarui|buat|hapus|commit|push|merge|branch|pr|pull request|workflow|deploy)\b/.test(value)) {
    return false;
  }
  const hasMutationVerb = /\b(buat(?:in)?|bikin(?:in)?|ubah|edit|perbarui|update|create|modify|write|tulis|hapus|delete|commit|push|merge|perbaiki|fix|implementasi|implement|refactor|tambah|tambahkan|add|deploy|jalankan|trigger|dispatch)\b/.test(value);
  const hasGithubTarget = /\b(github|repo|reponya|repository|branch|pull request|pr|workflow|commit|push|merge|file|kode|code|bug|fitur|feature)\b/.test(value);
  return hasMutationVerb && hasGithubTarget;
}

export function isInternalContinuationMessage(content: string): boolean {
  const value = content.toLowerCase().replace(/\s+/g, " ").trim();
  if (!value) return false;
  return (
    value.includes("langsung lanjutkan langkah berikutnya") ||
    (value.includes("sudah disetujui dan selesai dieksekusi") && value.includes("jangan minta persetujuan lagi"))
  );
}

export function asksForSupabase(input: string): boolean {
  const s = input.toLowerCase();
  return /\b(supabase|database|basis data|tabel|table|query sql|sql|postgres|postgre|log database)\b/.test(s);
}

export function requestedGoogleServices(input: string): ToolProvider[] {
  const value = input.toLowerCase();
  const services: ToolProvider[] = [];
  if (/\b(gmail|email|e-mail|kotak masuk|inbox|surat elektronik)\b/.test(value)) {
    services.push("google_gmail");
  }
  if (/\b(google drive|drive|file di drive|berkas di drive)\b/.test(value)) {
    services.push("google_drive");
  }
  if (/\b(google calendar|calendar|kalender|agenda)\b/.test(value)) {
    services.push("google_calendar");
  }
  return services;
}

export function selectToolsForTurn(
  prompt: string,
  context: ToolSelectionContext = {},
): Array<{ name: string; description: string; parameters: Record<string, unknown> }> {
  const followUpRef = /\b(file|folder|isi|isinya|buka|baca|nomor|lanjut|yang itu|tadi)\b/i.test(prompt);
  const recentUserText = followUpRef && Array.isArray(context.historyTexts)
    ? context.historyTexts.slice(-2).join(" ")
    : "";
  const combined = `${prompt} ${recentUserText}`.trim();

  const googleServices = new Set<ToolProvider>(requestedGoogleServices(combined));
  const includeAllGoogle = context.googleConnected === true;
  const wantsSupabase = asksForSupabase(combined);
  const allowWrite = context.allowWriteTools !== false;

  const asksGithubNow = asksForGithub(combined);
  const hasExplicitNonGithubIntent = (googleServices.size > 0 || wantsSupabase) && !asksGithubNow;
  const wantsGithubRead = asksGithubNow ||
    (!hasExplicitNonGithubIntent && (context.codingMode === true || !!context.activeRepo));
  const wantsGithubWrite = allowWrite && (
    asksForGithubWrite(prompt) ||
    (followUpRef &&
      /\b(lanjut|terapkan|eksekusi|kirim|commit|push|buat|ubah|edit|perbarui|pr|branch)\b/i.test(prompt) &&
      asksForGithub(recentUserText))
  );

  return ALL_PLUGIN_TOOLS
    .filter((tool) => {
      if (!allowWrite && tool.riskLevel !== "read") return false;
      if (tool.provider === "github") {
        return tool.riskLevel === "read" ? wantsGithubRead : wantsGithubWrite;
      }
      if (tool.provider === "supabase") return wantsSupabase;
      return includeAllGoogle || googleServices.has(tool.provider);
    })
    .map(({ name, description, parameters }) => ({ name, description, parameters }));
}

export function extractToolTarget(name: string, args: Record<string, unknown>): ToolTarget {
  const target: ToolTarget = {};
  const repo = cleanStr(args.repo, 120);
  const path = cleanStr(args.path, 200);
  const branch = cleanStr(args.branch ?? args.head ?? args.ref, 80);
  const query = cleanStr(args.query, 120);
  const workflow = cleanStr(args.workflow, 80);
  const messageId = cleanStr(args.messageId, 80);

  if (repo) target.repo = repo;
  if (path) target.path = path;
  if (branch) target.branch = branch;
  if (query) target.query = query;
  if (workflow) target.workflow = workflow;
  if (messageId) target.messageId = messageId;

  if (name.startsWith("google_drive_")) target.service = "Google Drive";
  else if (name.startsWith("google_calendar_")) target.service = "Google Calendar";
  else if (name.startsWith("google_gmail_")) target.service = "Gmail";
  else if (name.startsWith("supabase_")) target.service = "Supabase";
  else if (name.startsWith("github_")) target.service = "GitHub";

  return target;
}

export function describeToolStart(
  name: string,
  args: Record<string, unknown>,
): { title: string; summary: string; provider: ToolProvider; target: ToolTarget } {
  const def = getPluginTool(name);
  const provider: ToolProvider = def?.provider ?? "github";
  const target = extractToolTarget(name, args);
  const repo = target.repo ?? "repository";
  const path = target.path ?? "";
  const branch = target.branch ?? "";

  switch (name) {
    case "github_list_repos":
      return { title: "Memuat daftar repository GitHub", summary: "Mengambil daftar repo yang terhubung...", provider, target };
    case "github_list_files":
      return {
        title: `Membuka folder ${path || "/"}`,
        summary: `Menelusuri struktur ${repo}${path ? `/${path}` : "/"}`,
        provider,
        target,
      };
    case "github_read_file":
      return {
        title: `Membaca file ${path || repo}`,
        summary: `${repo}${path ? ` · ${path}` : ""}${branch ? ` (${branch})` : ""}`,
        provider,
        target,
      };
    case "github_create_branch":
      return {
        title: `Membuat branch ${branch || "baru"}`,
        summary: `Repository ${repo}`,
        provider,
        target,
      };
    case "github_create_or_update_file":
      return {
        title: `Menyiapkan perubahan ${path || "file"}`,
        summary: `${repo}${branch ? ` · branch ${branch}` : ""}`,
        provider,
        target,
      };
    case "github_create_pr":
      return {
        title: `Membuat Pull Request`,
        summary: `${repo} · ${branch || "branch"}`,
        provider,
        target,
      };
    case "github_trigger_workflow":
      return {
        title: `Menjalankan workflow ${target.workflow || ""}`.trim(),
        summary: `${repo}${branch ? ` (${branch})` : ""}`,
        provider,
        target,
      };
    case "google_drive_list_files":
      return {
        title: "Mencari file di Google Drive",
        summary: target.query ? `Kata kunci: "${target.query}"` : "Memuat file terbaru",
        provider,
        target,
      };
    case "google_calendar_list_events":
      return { title: "Membaca agenda Google Calendar", summary: "Memuat jadwal mendatang...", provider, target };
    case "google_gmail_list_messages":
      return {
        title: "Mencari email di Gmail",
        summary: target.query ? `Kata kunci: "${target.query}"` : "Memuat pesan terbaru",
        provider,
        target,
      };
    case "google_gmail_get_message":
      return { title: "Membaca isi email Gmail", summary: `ID pesan: ${target.messageId || "-"}`, provider, target };
    case "supabase_list_tables":
      return { title: "Membaca daftar tabel Supabase", summary: "Mengambil skema tabel (read-only)", provider, target };
    case "supabase_read_sql":
      return {
        title: "Menjalankan query SELECT Supabase",
        summary: target.query ? target.query.slice(0, 90) : "Query read-only",
        provider,
        target,
      };
    default:
      return {
        title: name.replace(/_/g, " ").replace(/\b\w/g, (c) => c.toUpperCase()),
        summary: "Sedang dijalankan...",
        provider,
        target,
      };
  }
}

export function describeToolResult(
  name: string,
  args: Record<string, unknown>,
  ok: boolean,
  result?: Record<string, unknown>,
): { title: string; summary: string } {
  const target = extractToolTarget(name, args);
  const status = ok ? "OK" : `gagal (${cleanStr(result?.code ?? result?.error, 40) || "error"})`;
  const repo = target.repo ?? "";
  const path = target.path ?? "";
  const branch = target.branch ?? "";

  if (!ok) {
    const start = describeToolStart(name, args);
    return { title: start.title.replace(/^(Membuka|Membaca|Memuat|Mencari|Menjalankan|Membuat|Menyiapkan)/, "Gagal $1".toLowerCase().replace(/^g/, "G")), summary: `${repo ? repo + (path ? "/" + path : "") + " → " : ""}${status}` };
  }

  switch (name) {
    case "github_list_repos":
      return { title: "Daftar repository dimuat", summary: `list repos → ${status}` };
    case "github_list_files":
      return { title: `Folder ${path || "/"} dibuka`, summary: `list ${repo}${path ? `/${path}` : "/"} → ${status}` };
    case "github_read_file":
      return { title: `File ${path || repo} dibaca`, summary: `read ${repo}/${path} → ${status}` };
    case "github_create_branch":
      return { title: `Branch ${branch} dibuat`, summary: `create branch ${branch} → ${status}` };
    case "github_create_or_update_file":
      return { title: `File ${path} diperbarui`, summary: `write ${repo}/${path} (${branch || "?"}) → ${status}` };
    case "github_create_pr":
      return { title: `PR ${branch} dibuat`, summary: `create PR ${branch} → ${status}` };
    case "google_drive_list_files":
      return { title: "File Google Drive dimuat", summary: `${target.query ? `"${target.query}" · ` : ""}${status}` };
    case "google_calendar_list_events":
      return { title: "Agenda Calendar dimuat", summary: status };
    case "google_gmail_list_messages":
      return { title: "Daftar email Gmail dimuat", summary: `${target.query ? `"${target.query}" · ` : ""}${status}` };
    case "google_gmail_get_message":
      return { title: "Isi email Gmail dibaca", summary: status };
    case "supabase_list_tables":
      return { title: "Skema tabel Supabase dimuat", summary: status };
    case "supabase_read_sql":
      return { title: "Query Supabase selesai", summary: status };
    default:
      return { title: name.replace(/_/g, " "), summary: `${name} → ${status}` };
  }
}

/**
 * Projects verbose API payloads (e.g. GitHub repo objects) and caps serialized JSON
 * so multi-step tool loops do not bloat token usage or memory.
 */
export function projectAndTruncateToolResult(
  name: string,
  data: Record<string, unknown>,
  maxChars = DEFAULT_MAX_TOOL_JSON_CHARS,
): { payload: Record<string, unknown>; bytesReturned: number; truncated: boolean } {
  let projected: Record<string, unknown> = data;
  if (name === "github_list_repos" && Array.isArray(data.result)) {
    projected = {
      ...data,
      result: data.result.slice(0, 60).map((item) => {
        const r = item && typeof item === "object" ? (item as Record<string, unknown>) : {};
        return {
          full_name: r.full_name,
          private: r.private,
          default_branch: r.default_branch,
          updated_at: r.updated_at,
        };
      }),
    };
  }
  const serialized = JSON.stringify(projected);
  const bytesReturned = serialized.length;
  if (serialized.length <= maxChars) {
    return { payload: projected, bytesReturned, truncated: false };
  }
  // If reading a file, truncate content field cleanly instead of breaking JSON
  if (
    name === "github_read_file" &&
    projected.result &&
    typeof projected.result === "object" &&
    typeof (projected.result as Record<string, unknown>).content === "string"
  ) {
    const resObj = projected.result as Record<string, unknown>;
    const content = resObj.content as string;
    const budget = Math.max(2000, maxChars - 1000);
    return {
      payload: {
        ...projected,
        truncated: true,
        result: {
          ...resObj,
          content: content.slice(0, budget) + "\n\n... [konten dipotong karena terlalu panjang]",
          truncated: true,
          original_length: content.length,
        },
      },
      bytesReturned,
      truncated: true,
    };
  }
  return {
    payload: {
      ok: projected.ok ?? true,
      truncated: true,
      original_length: serialized.length,
      partial_json: serialized.slice(0, maxChars),
    },
    bytesReturned,
    truncated: true,
  };
}
