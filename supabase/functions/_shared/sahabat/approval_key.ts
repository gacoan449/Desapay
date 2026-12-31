// Kunci resource kanonik untuk dedup approval. Murni (tanpa I/O) agar mudah diuji.
type Args = Record<string, unknown>;

const str = (v: unknown) => (typeof v === "string" ? v.trim() : "");

function stable(value: unknown): string {
  if (Array.isArray(value)) return "[" + value.map(stable).join(",") + "]";
  if (value && typeof value === "object") {
    const o = value as Args;
    // Abaikan key bernilai undefined agar konsisten dengan key yang tidak dikirim.
    const keys = Object.keys(o)
      .filter((k) => o[k] !== undefined)
      .sort();
    return "{" + keys.map((k) => JSON.stringify(k) + ":" + stable(o[k])).join(",") + "}";
  }
  return JSON.stringify(value ?? null);
}

async function sha256(input: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

function normalizeRef(v: unknown): string {
  return str(v).replace(/^refs\/heads\//, ""); // nama branch peka huruf besar
}

function normalizePath(v: unknown): string {
  return str(v).replace(/^\/+/, "");
}

function stripOwnerPrefix(head: string, repo: string): string {
  const owner = repo.split("/")[0] + ":";
  if (repo.includes("/") && head.toLowerCase().startsWith(owner)) {
    return head.slice(owner.length);
  }
  return head;
}

export async function approvalResourceKey(
  toolName: string,
  args: Args,
  defaultBranch = "main",
): Promise<string> {
  const repo = str(args.repo).toLowerCase(); // owner/repo GitHub tidak peka huruf besar
  if (toolName === "github_create_pr" || toolName === "create_pr") {
    const head = normalizeRef(stripOwnerPrefix(str(args.head), repo));
    const base = normalizeRef(args.base) || defaultBranch;
    return JSON.stringify(["pr", repo, head, base]);
  }
  if (toolName === "github_create_branch" || toolName === "create_branch") {
    return JSON.stringify(["branch", repo, normalizeRef(args.branch)]);
  }
  if (toolName === "github_submit_pr_bundle" || toolName === "submit_pr_bundle") {
    const head = normalizeRef(stripOwnerPrefix(str(args.head), repo));
    const base = normalizeRef(args.base) || defaultBranch;
    const rawFiles = Array.isArray(args.files) ? args.files : [];
    const normFiles = rawFiles
      .filter((f): f is Args => Boolean(f && typeof f === "object"))
      .map((f) => ({
        path: normalizePath(f.path),
        content: typeof f.content === "string" ? f.content : "",
      }))
      .sort((a, b) => a.path.localeCompare(b.path));
    return "bundle:" + await sha256(JSON.stringify(["bundle", repo, head, base, normFiles]));
  }
  // Tool lain: isi yang berbeda adalah aksi yang berbeda (pesan commit diabaikan).
  const { message: _message, ...rest } = args;
  const normalized: Args = { ...rest, repo };
  if (normalized.path !== undefined) normalized.path = normalizePath(normalized.path);
  if (normalized.branch !== undefined) normalized.branch = normalizeRef(normalized.branch);
  return "sha256:" + await sha256(toolName + stable(normalized));
}

/** Baris fakta untuk model. Nama repo/branch/label dibersihkan karena berasal dari argumen model. */
export function pendingFact(rows: Array<{ action_type: string; args: Args }>): string {
  if (!rows.length) return "";
  const clean = (v: unknown) => str(v).replace(/[^A-Za-z0-9._\/-]/g, "").slice(0, 80);
  const cleanLabel = (v: unknown) => str(v).replace(/[^A-Za-z0-9._\/:\s-]/g, "").replace(/\s+/g, " ").trim().slice(0, 60);
  const items = rows.map(({ action_type, args }) => {
    const act = clean(action_type);
    const repo = clean(args.repo);
    if (act === "create_pr" || act === "github_create_pr") {
      return `${act} ${repo} ${clean(args.head)}->${clean(args.base) || "main"}`;
    }
    if (act === "submit_pr_bundle" || act === "github_submit_pr_bundle") {
      const count = Array.isArray(args.files) ? args.files.length : 0;
      return `${act} ${repo} ${clean(args.head)}->${clean(args.base) || "main"} (${count} file)`;
    }
    const target = clean(args.path || args.branch || args.workflow);
    if (repo || target) {
      return [act, repo, target].filter(Boolean).join(" ");
    }
    const fallback = cleanLabel(args.summary || args.title || args.query || args.calendarId || args.eventId || args.messageId);
    return fallback ? `${act} (${fallback})` : act;
  });
  return ` Pending (menunggu persetujuan, belum dijalankan): ${items.join("; ")}.`;
}

/** Ringkas hasil eksekusi GitHub API agar hemat token dan tidak membocorkan data mentah. */
export function trimGithubResult(action: string, raw: Record<string, unknown>, context: Args = {}): Record<string, unknown> {
  const shortSha = (v: unknown) => {
    const s = str(v);
    return s ? s.slice(0, 8) : undefined;
  };
  const repo = str(raw.repo || context.repo);
  if (action === "create_branch") {
    const obj = (raw.object && typeof raw.object === "object" ? raw.object : {}) as Args;
    return {
      action,
      repo,
      branch: normalizeRef(raw.branch || raw.ref || context.branch),
      base_sha: shortSha(raw.base_sha || obj.sha),
      status: str(raw.status) || "ok",
    };
  }
  if (action === "create_or_update_file") {
    const commit = (raw.commit && typeof raw.commit === "object" ? raw.commit : {}) as Args;
    const content = (raw.content && typeof raw.content === "object" ? raw.content : {}) as Args;
    return {
      action,
      repo,
      branch: normalizeRef(raw.branch || context.branch),
      path: normalizePath(raw.path || content.path || context.path),
      commit_sha: shortSha(raw.commit_sha || commit.sha),
      status: str(raw.status) || "ok",
    };
  }
  if (action === "create_pr") {
    const prNumber = raw.pr_number ?? raw.number;
    return {
      action,
      repo,
      head: normalizeRef(raw.head || context.head),
      base: normalizeRef(raw.base || context.base),
      ...(prNumber !== undefined ? { pr_number: prNumber } : {}),
      ...(raw.html_url ? { html_url: str(raw.html_url) } : {}),
      status: str(raw.status) || "ok",
    };
  }
  return {
    action,
    ...(repo ? { repo } : {}),
    status: str(raw.status) || "ok",
  };
}
