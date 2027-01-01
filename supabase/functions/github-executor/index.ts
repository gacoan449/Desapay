import { hasCompleteFileReadCoverage, sliceFileContent } from "../_shared/sahabat/agent_runtime.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { ALL_PLUGIN_TOOLS, getGeminiFunctionDeclarations, getPluginTool, MUTATING_TOOL_NAMES } from "../_shared/sahabat/plugins/registry.ts";
import { validatePluginArguments } from "../_shared/sahabat/plugins/validation.ts";

type Args = Record<string, string | number | boolean | undefined>;
const cors = {"Access-Control-Allow-Origin":"*", "Access-Control-Allow-Headers":"authorization, apikey, content-type", "Access-Control-Allow-Methods":"POST, OPTIONS", "Content-Type":"application/json"};
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers:cors});
const tools = getGeminiFunctionDeclarations("github");
async function decryptToken(value: string, secret: string): Promise<string> {
  const parts = value.split(".");
  if (parts.length !== 3 || parts[0] !== "v1") throw new Error("stored_token_format_invalid");
  const raw = Uint8Array.from(atob(secret), c => c.charCodeAt(0));
  if (raw.length !== 32) throw new Error("encryption_key_invalid");
  const key = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["decrypt"]);
  const iv = Uint8Array.from(atob(parts[1]), c => c.charCodeAt(0));
  const data = Uint8Array.from(atob(parts[2]), c => c.charCodeAt(0));
  return new TextDecoder().decode(await crypto.subtle.decrypt({name:"AES-GCM",iv},key,data));
}
const GH_TIMEOUT_MS = 18_000;
const MAX_WRITE_CONTENT_BYTES = 512_000;
const PROTECTED_BRANCHES = new Set(["main", "master"]);
const MUTATING_TOOLS = MUTATING_TOOL_NAMES;

function assertSafeRepoPath(rawPath: unknown, required = false): string {
  const cleaned = String(rawPath ?? "").trim().replaceAll("\\", "/");
  if (!cleaned) {
    if (required) {
      throw new GithubToolError({
        ok: false,
        status: 400,
        code: "path_required",
        message: "Path file wajib diisi.",
        retryable: false,
        hint: "Gunakan github_list_files untuk melihat struktur folder terlebih dahulu.",
      });
    }
    return "";
  }
  const segments = cleaned.split("/").filter(Boolean);
  if (segments.some((seg) => seg === ".." || seg === ".")) {
    throw new GithubToolError({
      ok: false,
      status: 400,
      code: "invalid_path",
      message: "Path mengandung segmen tidak valid ('..' atau '.').",
      retryable: false,
      hint: "Gunakan path relatif bersih dari root repository.",
    });
  }
  return segments.join("/");
}

function encodeBase64Utf8(content: string): string {
  const bytes = new TextEncoder().encode(content);
  if (bytes.byteLength > MAX_WRITE_CONTENT_BYTES) {
    throw new GithubToolError({
      ok: false,
      status: 413,
      code: "file_too_large",
      message: `Ukuran file melebihi batas ${Math.floor(MAX_WRITE_CONTENT_BYTES / 1024)} KB.`,
      retryable: false,
      hint: "Pecah perubahan ke file lebih kecil atau edit bagian yang diperlukan saja.",
    });
  }
  const chunkSize = 0x8000;
  let binary = "";
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

async function assertWritableBranch(branch: string | undefined, token?: string, repo?: string): Promise<string> {
  const clean = (branch ?? "").trim();
  if (!clean) {
    throw new GithubToolError({
      ok: false,
      status: 400,
      code: "protected_branch_required",
      message: "Target branch wajib ditentukan dan tidak boleh main/master.",
      retryable: false,
      hint: "Buat branch baru terlebih dahulu dengan github_create_branch (mis. ai/<topik>) lalu commit ke branch tersebut.",
    });
  }
  if (PROTECTED_BRANCHES.has(clean.toLowerCase())) {
    throw new GithubToolError({
      ok: false,
      status: 403,
      code: "protected_branch_blocked",
      message: `Commit atau edit langsung ke branch '${clean}' diblokir demi keamanan.`,
      retryable: false,
      hint: "Buat branch baru (mis. ai/<topik>) dengan github_create_branch, commit perubahan di sana, lalu buka Pull Request ke main.",
    });
  }
  if (token && repo) {
    try {
      const repoInfo = await gh(token, `/repos/${repo}`) as Record<string, unknown>;
      const defaultBranch = typeof repoInfo?.default_branch === "string" ? repoInfo.default_branch.trim() : "";
      if (defaultBranch && clean.toLowerCase() === defaultBranch.toLowerCase()) {
        throw new GithubToolError({
          ok: false,
          status: 403,
          code: "protected_branch_blocked",
          message: `Commit atau edit langsung ke default branch '${defaultBranch}' diblokir demi keamanan.`,
          retryable: false,
          hint: `Buat branch baru (mis. ai/<topik>) dari '${defaultBranch}', commit di sana, lalu buka Pull Request.`,
        });
      }
    } catch (e) {
      if (e instanceof GithubToolError && e.payload.code === "protected_branch_blocked") throw e;
    }
  }
  return clean;
}
async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}
export function hasApprovalCredentials(name: string, body: Record<string, unknown>): boolean {
  if (!MUTATING_TOOLS.has(name)) return true;
  return typeof body.approval_id === "string" && body.approval_id.length > 0 &&
    typeof body.approval_token === "string" && body.approval_token.length >= 24;
}
function stableJson(value: unknown): string {
  if (Array.isArray(value)) return "[" + value.map(stableJson).join(",") + "]";
  if (value && typeof value === "object") {
    const record = value as Record<string, unknown>;
    return "{" + Object.keys(record).sort().map((key) => JSON.stringify(key) + ":" + stableJson(record[key])).join(",") + "}";
  }
  return JSON.stringify(value) ?? "null";
}
export function matchesApprovalPayload(
  name: string,
  approvedPayload: Record<string, unknown>,
  requestedArgs: unknown,
): boolean {
  const approvedArgs = approvedPayload.args && typeof approvedPayload.args === "object"
    ? approvedPayload.args : {};
  const suppliedArgs = requestedArgs && typeof requestedArgs === "object" ? requestedArgs : {};
  return approvedPayload.tool_name === name && stableJson(approvedArgs) === stableJson(suppliedArgs);
}
async function consumeApproval(admin: any, userId: string, name: string, body: Record<string, unknown>): Promise<boolean> {
  const approvalId = typeof body.approval_id === "string" ? body.approval_id : "";
  const approvalToken = typeof body.approval_token === "string" ? body.approval_token : "";
  if (!approvalId || !approvalToken || approvalToken.length < 24) return false;
  const actionType = name.replace(/^github_/, "");
  const { data, error } = await admin.rpc("consume_agent_approval", {
    p_approval_id: approvalId,
    p_user_id: userId,
    p_action_type: actionType,
    p_token_hash: await sha256Hex(approvalToken),
  });
  if (error) {
    console.error("github-executor approval lookup unavailable", error.code || "db_error");
    return false;
  }
  if (!data || typeof data !== "object") return false;
  return matchesApprovalPayload(name, data as Record<string, unknown>, body.args);
}

interface StructuredGhError {
  ok: false;
  status: number;
  code: string;
  message: string;
  retryable: boolean;
  hint: string;
}

class GithubToolError extends Error {
  readonly payload: StructuredGhError;
  constructor(payload: StructuredGhError) {
    super(payload.message);
    this.name = "GithubToolError";
    this.payload = payload;
  }
}

function classifyGhError(status: number, message: string): StructuredGhError {
  if (status === 401) {
    return { ok: false, status, code: "github_unauthorized", message, retryable: false, hint: "Token GitHub tidak valid atau dicabut. Minta pengguna menghubungkan ulang GitHub di Plugin Hub." };
  }
  if (status === 403) {
    const rateLimited = /rate limit/i.test(message);
    return {
      ok: false,
      status,
      code: rateLimited ? "github_rate_limited" : "github_forbidden",
      message,
      retryable: rateLimited,
      hint: rateLimited
        ? "Batas rate limit GitHub tercapai. Tunggu sebentar sebelum mencoba lagi."
        : "Akses ditolak. Periksa scope token atau izin repo.",
    };
  }
  if (status === 404) {
    return { ok: false, status, code: "github_not_found", message, retryable: false, hint: "Repo, branch, atau path tidak ditemukan. Gunakan github_list_repos atau github_list_files untuk memastikan nama yang tepat." };
  }
  if (status === 409) {
    return { ok: false, status, code: "github_conflict", message, retryable: true, hint: "Terjadi konflik SHA/ref. Baca ulang file atau branch terbaru sebelum mencoba lagi." };
  }
  if (status === 422) {
    return { ok: false, status, code: "github_unprocessable", message, retryable: false, hint: "Parameter permintaan tidak valid (mis. branch sudah ada atau format salah)." };
  }
  if (status === 504 || status === 408) {
    return { ok: false, status, code: "github_timeout", message, retryable: true, hint: "Pemanggilan GitHub melewati batas waktu. Coba lagi dengan cakupan lebih kecil." };
  }
  return {
    ok: false,
    status: status || 502,
    code: status ? `github_api_${status}` : "github_request_failed",
    message,
    retryable: status >= 500 || status === 429,
    hint: "Terjadi kesalahan sementara pada GitHub API. Coba ulangi langkah ini.",
  };
}

async function gh(token: string, path: string, method = "GET", body?: unknown) {
  let res: Response;
  try {
    res = await fetch("https://api.github.com" + path, {
      method,
      headers: {
        Authorization: `Bearer ${token}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "Content-Type": "application/json",
      },
      signal: AbortSignal.timeout(GH_TIMEOUT_MS),
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
  } catch (err) {
    const isTimeout = err instanceof Error && (err.name === "TimeoutError" || err.name === "AbortError");
    throw new GithubToolError(classifyGhError(
      isTimeout ? 504 : 502,
      isTimeout ? `GitHub API timeout after ${GH_TIMEOUT_MS}ms` : (err instanceof Error ? err.message : "network_error"),
    ));
  }
  const raw = await res.text();
  let data: unknown = null;
  try { data = raw ? JSON.parse(raw) : null; } catch { data = raw; }
  if (!res.ok) {
    const msg = typeof data === "object" && data && "message" in data ? String((data as { message: string }).message) : "request_failed";
    throw new GithubToolError(classifyGhError(res.status, `github_api_${res.status}: ${msg}`));
  }
  return data;
}
const enc = (s: string) => s.split("/").map(encodeURIComponent).join("/");
export function applyExactTextPatches(
  source: string,
  patches: readonly { search: string; replace: string }[],
): string {
  let output = source;
  for (const patch of patches) {
    if (!patch.search) throw new Error("patch_search_empty");
    const first = output.indexOf(patch.search);
    if (first < 0 || output.indexOf(patch.search, first + patch.search.length) >= 0) {
      throw new Error("patch_match_must_be_unique");
    }
    output = output.slice(0, first) + patch.replace + output.slice(first + patch.search.length);
  }
  return output;
}

export function sanitizeWorkflowLog(raw: string, maxChars = 12_000): { log: string; truncated: boolean } {
  const bounded = raw.length > maxChars ? raw.slice(-maxChars) : raw;
  const redacted = bounded
    .replace(/\b(?:gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]{20,})\b/g, "[REDACTED_GITHUB_TOKEN]")
    .replace(/(authorization\s*:\s*bearer\s+)[^\s"'<>]+/gi, "$1[REDACTED]")
    .replace(/(["']?(?:access_token|refresh_token|client_secret|api_key|private_key|password|token|secret)["']?\s*[:=]\s*["']?)[^\s,"'}]+/gi, "$1[REDACTED]")
    .replace(/(\b[A-Z0-9_]*(?:TOKEN|SECRET|PASSWORD|API_KEY|PRIVATE_KEY)[A-Z0-9_]*\s*=\s*)[^\s]+/g, "$1[REDACTED]");
  return { log: redacted, truncated: raw.length > maxChars };
}

async function execute(token: string, name: string, a: Args, admin?: any, userId = "", runId = ""): Promise<unknown> {
  const repo = String(a.repo ?? "");
  if (name !== "github_list_repos" && !/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repo)) {
    throw new GithubToolError({
      ok: false,
      status: 400,
      code: "invalid_repo",
      message: "Format repo harus 'owner/repo'.",
      retryable: false,
      hint: "Gunakan github_list_repos untuk mendapatkan nama lengkap owner/repo.",
    });
  }
  switch(name) {
    case "github_list_repos": return await gh(token, `/user/repos?per_page=${Math.min(100,Math.max(1,Number(a.per_page)||30))}&visibility=${encodeURIComponent(String(a.visibility||"all"))}&sort=updated`);
    case "github_list_files": {
      const path = assertSafeRepoPath(a.path, false);
      const query = a.ref ? "?ref=" + encodeURIComponent(String(a.ref)) : "";
      const result = await gh(token, `/repos/${repo}/contents${path ? "/" + enc(path) : ""}${query}`);
      const entries = (Array.isArray(result) ? result : [result]) as Record<string,unknown>[];
      return {
        repo,
        path: path || ".",
        ref: a.ref ? String(a.ref) : null,
        entries: entries.filter((entry) => entry && typeof entry === "object").slice(0,200).map((entry) => ({
          name: typeof entry.name === "string" ? entry.name : "",
          path: typeof entry.path === "string" ? entry.path : "",
          type: typeof entry.type === "string" ? entry.type : "unknown",
          size: typeof entry.size === "number" ? entry.size : null,
        })),
      };
    }
    case "github_read_file": {
      const path = assertSafeRepoPath(a.path, true);
      const result = await gh(token, `/repos/${repo}/contents/${enc(path)}${a.ref ? "?ref="+encodeURIComponent(String(a.ref)) : ""}`);
      if (Array.isArray(result)) {
        const entries = (result as Record<string,unknown>[]).slice(0,200).map((entry) => ({
          name: typeof entry.name === "string" ? entry.name : "",
          path: typeof entry.path === "string" ? entry.path : "",
          type: typeof entry.type === "string" ? entry.type : "unknown",
        }));
        return {type:"directory",path,entries};
      }
      if (!result || typeof result !== "object" || (result as Record<string,unknown>).type !== "file") {
        throw new GithubToolError({
          ok: false, status: 400, code: "path_not_a_file",
          message: "Path bukan file teks.", retryable: false,
          hint: "Gunakan github_list_files untuk melihat isi folder.",
        });
      }
      const data = result as Record<string,unknown>;
      if (data.encoding !== "base64" || typeof data.content !== "string" || !data.content.trim()) {
        throw new GithubToolError({
          ok: false, status: 400,
          code: typeof data.size === "number" && data.size > 0 ? "file_too_large" : "file_empty",
          message: typeof data.size === "number" && data.size > 0 ? "File terlalu besar atau isi tidak tersedia." : "File kosong.",
          retryable: false, hint: "Pilih file teks yang lebih kecil atau cek path lain.",
        });
      }
      let bytes: Uint8Array;
      try {
        const encoded = String(data.content).replaceAll(" ", "").replaceAll("\n", "").replaceAll("\r", "").replaceAll("\t", "");
        const decoded = atob(encoded);
        bytes = Uint8Array.from(decoded, c=>c.charCodeAt(0));
      } catch {
        throw new GithubToolError({
          ok: false, status: 400, code: "invalid_base64",
          message: "Encoding base64 file tidak valid.", retryable: false, hint: "Periksa file di GitHub.",
        });
      }
      let content: string;
      try {
        content = new TextDecoder("utf-8", {fatal:true}).decode(bytes);
      } catch {
        throw new GithubToolError({
          ok: false, status: 400, code: "binary_file_not_supported",
          message: "File biner tidak dapat dibaca sebagai teks.", retryable: false,
          hint: "Gunakan github_list_files untuk memilih file teks/kode.",
        });
      }
      const chunk = sliceFileContent(
        content,
        Number.isSafeInteger(a.offset) ? Number(a.offset) : 0,
        Number.isSafeInteger(a.limit) ? Number(a.limit) : 40_000,
      );
      return {path:data.path,sha:data.sha,encoding:data.encoding,size:data.size,...chunk};
    }
    case "github_create_or_update_file": {
      const path = assertSafeRepoPath(a.path, true);
      const branch = await assertWritableBranch(a.branch ? String(a.branch) : undefined, token, repo);
      let sha: string | undefined;
      try {
        const old = await gh(token, `/repos/${repo}/contents/${enc(path)}?ref=${encodeURIComponent(branch)}`) as Record<string, unknown>;
        if (typeof old.sha === "string") sha = old.sha;
      } catch (e) {
        if (!(e instanceof GithubToolError && e.payload.status === 404)) throw e;
      }
      if (sha && runId) {
        if (!admin || !userId) throw new GithubToolError({
          ok:false,status:503,code:"file_read_guard_unavailable",
          message:"Status pembacaan file tidak dapat diverifikasi; overwrite diblokir.",
          retryable:false,hint:"Mulai ulang run atau baca file lengkap sebelum menulis.",
        });
        const {data:ownedRun,error:runError}=await admin.from("agent_runs").select("id")
          .eq("id",runId).eq("user_id",userId).maybeSingle();
        if (runError || !ownedRun) throw new GithubToolError({
          ok:false,status:403,code:"agent_run_ownership_failed",
          message:"Run checkpoint bukan milik akun ini atau tidak dapat diverifikasi.",
          retryable:false,hint:"Gunakan run_id yang valid milik akun terhubung.",
        });
        const {data:reads,error:readError}=await admin.from("agent_artifacts").select("metadata")
          .eq("run_id",runId).contains("metadata",{kind:"github_file_read",repo,path})
          .order("created_at",{ascending:true});
        if (readError) throw new GithubToolError({
          ok:false,status:503,code:"file_read_guard_unavailable",
          message:"Riwayat pembacaan file tidak dapat diverifikasi; overwrite diblokir.",
          retryable:false,hint:"Baca file lengkap kembali sebelum overwrite.",
        });
        const ranges: Array<{offset:unknown;total_chars:unknown;next_offset:unknown}> =
          (Array.isArray(reads)?reads:[]).map((row:any)=>row?.metadata&&typeof row.metadata==="object"?row.metadata as Record<string,unknown>:{} )
            .filter((meta)=>Number.isFinite(Number(meta.offset))&&Number.isFinite(Number(meta.total_chars)))
            .map((meta)=>({offset:meta.offset,total_chars:meta.total_chars,next_offset:meta.next_offset}));
        if(!hasCompleteFileReadCoverage(ranges)) throw new GithubToolError({
          ok:false,status:409,code:"file_read_incomplete",
          message:"Overwrite penuh ditolak karena rentang pembacaan file belum mencakup seluruh isi.",
          retryable:false,hint:"Baca seluruh rentang berurutan dari offset 0 sampai next_offset null sebelum overwrite.",
        });
      }
      const payload: Record<string, unknown> = {
        message: String(a.message),
        content: encodeBase64Utf8(String(a.content)),
        branch,
      };
      if (sha) payload.sha = sha;
      const result = await gh(token, `/repos/${repo}/contents/${enc(path)}`, "PUT", payload) as Record<string, unknown>;
      const contentObj = result?.content && typeof result.content === "object" ? result.content as Record<string, unknown> : {};
      const commitObj = result?.commit && typeof result.commit === "object" ? result.commit as Record<string, unknown> : {};
      const commitSha = typeof commitObj.sha === "string" ? commitObj.sha : null;
      return {
        action: "create_or_update_file",
        repo,
        branch,
        path,
        commit_sha: commitSha ? commitSha.slice(0, 8) : null,
        status: sha ? "updated" : "created",
        commit_meta: {
          repo,
          branch,
          path,
          action: sha ? "updated" : "created",
          message: String(a.message),
          commit_sha: commitSha,
          file_sha: typeof contentObj.sha === "string" ? contentObj.sha : null,
          html_url: typeof commitObj.html_url === "string" ? commitObj.html_url : (typeof contentObj.html_url === "string" ? contentObj.html_url : null),
        },
      };
    }
    case "github_create_branch": {
      const base = String(a.base || "main");
      const newBranch = await assertWritableBranch(a.branch ? String(a.branch) : undefined, token, repo);
      const ref = await gh(token, `/repos/${repo}/git/ref/heads/${encodeURIComponent(base)}`) as Record<string, unknown>;
      const object = ref.object as Record<string, unknown>;
      const baseSha = typeof object?.sha === "string" ? object.sha : null;
      await gh(token, `/repos/${repo}/git/refs`, "POST", { ref: `refs/heads/${newBranch}`, sha: baseSha });
      return {
        action: "create_branch",
        repo,
        branch: newBranch,
        base_sha: baseSha ? baseSha.slice(0, 8) : null,
        status: "created",
        branch_meta: {
          repo,
          branch: newBranch,
          base,
          sha: baseSha,
        },
      };
    }
    case "github_create_pr": {
      const result = await gh(token, `/repos/${repo}/pulls`, "POST", { title: a.title, body: a.body || "", head: a.head, base: a.base }) as Record<string, unknown>;
      const prNumber = typeof result?.number === "number" ? result.number : null;
      const htmlUrl = typeof result?.html_url === "string" ? result.html_url : null;
      return {
        action: "create_pr",
        repo,
        head: String(a.head || ""),
        base: String(a.base || ""),
        pr_number: prNumber,
        html_url: htmlUrl,
        status: typeof result?.state === "string" ? result.state : "open",
        pr_meta: {
          repo,
          number: prNumber,
          title: typeof result?.title === "string" ? result.title : String(a.title || ""),
          head: String(a.head || ""),
          base: String(a.base || ""),
          state: typeof result?.state === "string" ? result.state : "open",
          html_url: htmlUrl,
        },
      };
    }
    case "github_submit_pr_bundle": {
      const base = String(a.base || "main").replace(/^refs\/heads\//, "");
      const head = await assertWritableBranch(a.head ? String(a.head) : undefined, token, repo);
      const rawFiles = Array.isArray(a.files) ? a.files as Args[] : [];
      if (!rawFiles.length) {
        throw new GithubToolError({
          ok: false, status: 400, code: "bundle_empty_files",
          message: "Bundle perubahan harus berisi minimal satu file.", retryable: false,
          hint: "Sertakan array files dengan path dan content.",
        });
      }
      const completed: Array<Record<string, unknown>> = [];
      // 1) Buat branch jika belum ada (idempoten).
      let branchStatus = "existing";
      let baseSha: string | null = null;
      try {
        const existingRef = await gh(token, `/repos/${repo}/git/ref/heads/${encodeURIComponent(head)}`) as Record<string, unknown>;
        const existingObj = existingRef?.object as Record<string, unknown> | undefined;
        baseSha = typeof existingObj?.sha === "string" ? existingObj.sha : null;
      } catch (e) {
        if (!(e instanceof GithubToolError && e.payload.status === 404)) throw e;
        const baseRef = await gh(token, `/repos/${repo}/git/ref/heads/${encodeURIComponent(base)}`) as Record<string, unknown>;
        const baseObj = baseRef?.object as Record<string, unknown> | undefined;
        baseSha = typeof baseObj?.sha === "string" ? baseObj.sha : null;
        await gh(token, `/repos/${repo}/git/refs`, "POST", { ref: `refs/heads/${head}`, sha: baseSha });
        branchStatus = "created";
      }
      completed.push({ step: "branch", branch: head, base_sha: baseSha ? baseSha.slice(0, 8) : null, status: branchStatus });

      // 2) Commit/update setiap file secara berurutan.
      for (const f of rawFiles) {
        const filePath = assertSafeRepoPath(f.path, true);
        const content = String(f.content ?? "");
        const commitMsg = String(f.message || a.title || `chore: update ${filePath}`);
        let sha: string | undefined;
        try {
          const old = await gh(token, `/repos/${repo}/contents/${enc(filePath)}?ref=${encodeURIComponent(head)}`) as Record<string, unknown>;
          if (typeof old.sha === "string") sha = old.sha;
        } catch (e) {
          if (!(e instanceof GithubToolError && e.payload.status === 404)) {
            return {
              action: "submit_pr_bundle", repo, head, base, status: "partial_failure",
              completed, failed_step: { step: "file", path: filePath, error: e instanceof Error ? e.message : "file_check_failed" },
            };
          }
        }
        try {
          const putPayload: Record<string, unknown> = {
            message: commitMsg, content: encodeBase64Utf8(content), branch: head,
          };
          if (sha) putPayload.sha = sha;
          const res = await gh(token, `/repos/${repo}/contents/${enc(filePath)}`, "PUT", putPayload) as Record<string, unknown>;
          const commitObj = res?.commit && typeof res.commit === "object" ? res.commit as Record<string, unknown> : {};
          const commitSha = typeof commitObj.sha === "string" ? commitObj.sha.slice(0, 8) : null;
          completed.push({ step: "file", path: filePath, commit_sha: commitSha, status: sha ? "updated" : "created" });
        } catch (e) {
          return {
            action: "submit_pr_bundle", repo, head, base, status: "partial_failure",
            completed, failed_step: { step: "file", path: filePath, error: e instanceof Error ? e.message : "file_commit_failed" },
          };
        }
      }

      // 3) Buka PR jika belum ada PR terbuka untuk head -> base (idempoten).
      const owner = repo.split("/")[0];
      const existingPrs = await gh(token, `/repos/${repo}/pulls?state=open&head=${encodeURIComponent(`${owner}:${head}`)}&base=${encodeURIComponent(base)}`) as Record<string, unknown>[];
      let pr: Record<string, unknown> | null = Array.isArray(existingPrs) && existingPrs.length > 0 ? existingPrs[0] : null;
      let prStatus = "existing";
      if (!pr) {
        try {
          pr = await gh(token, `/repos/${repo}/pulls`, "POST", {
            title: String(a.title || `PR from ${head}`),
            body: String(a.body || ""),
            head,
            base,
          }) as Record<string, unknown>;
          prStatus = "created";
        } catch (e) {
          return {
            action: "submit_pr_bundle", repo, head, base, status: "partial_failure",
            completed, failed_step: { step: "pr", error: e instanceof Error ? e.message : "pr_create_failed" },
          };
        }
      }
      const prNumber = typeof pr?.number === "number" ? pr.number : null;
      const htmlUrl = typeof pr?.html_url === "string" ? pr.html_url : null;
      completed.push({ step: "pr", pr_number: prNumber, html_url: htmlUrl, status: prStatus });
      return {
        action: "submit_pr_bundle",
        repo,
        head,
        base,
        pr_number: prNumber,
        html_url: htmlUrl,
        status: prStatus === "existing" ? "completed_existing_pr" : "completed",
        completed,
      };
    }
    case "github_code_search": {
      const query=String(a.query||"").trim();
      if (!query || query.length>200) throw new GithubToolError({ok:false,status:400,code:"invalid_search_query",message:"Query pencarian tidak valid.",retryable:false,hint:"Gunakan kata kunci kode yang lebih singkat."});
      const perPage=Math.max(1,Math.min(30,Number(a.per_page)||20));
      const result=await gh(token,`/search/code?q=${encodeURIComponent(query+" repo:"+repo)}&per_page=${perPage}`) as Record<string,unknown>;
      const items=Array.isArray(result.items)?result.items as Record<string,unknown>[]:[];
      return {repo,total_count:Number(result.total_count||0),items:items.slice(0,perPage).map(x=>({name:x.name,path:x.path,sha:x.sha,html_url:x.html_url}))};
    }
    case "github_read_many_files": {
      const paths=Array.isArray(a.paths)?a.paths.filter((x):x is string=>typeof x==="string").slice(0,5):[];
      if (!paths.length) throw new GithubToolError({ok:false,status:400,code:"paths_required",message:"Daftar path wajib diisi.",retryable:false,hint:"Kirim satu sampai lima path file."});
      const files=[];
      for (const path of paths) files.push(await execute(token,"github_read_file",{repo,path,ref:a.ref,offset:0,limit:8000}));
      return {repo,files};
    }
    case "github_compare_refs": {
      const base=String(a.base||"").trim(),head=String(a.head||"").trim();
      if(!base||!head||base.length>160||head.length>160) throw new GithubToolError({ok:false,status:400,code:"invalid_compare_refs",message:"Branch atau commit pembanding tidak valid.",retryable:false,hint:"Berikan base dan head yang valid."});
      const result=await gh(token,`/repos/${repo}/compare/${encodeURIComponent(base)}...${encodeURIComponent(head)}`) as Record<string,unknown>;
      const files=Array.isArray(result.files)?result.files as Record<string,unknown>[]:[];
      return {repo,base,head,status:result.status,ahead_by:result.ahead_by,behind_by:result.behind_by,total_commits:result.total_commits,files:files.slice(0,100).map(x=>({filename:x.filename,status:x.status,additions:x.additions,deletions:x.deletions,changes:x.changes}))};
    }
    case "github_list_workflows": {
      const result=await gh(token,`/repos/${repo}/actions/workflows?per_page=100`) as Record<string,unknown>;
      const workflows=Array.isArray(result.workflows)?result.workflows as Record<string,unknown>[]:[];
      return {repo,total_count:Number(result.total_count||0),workflows:workflows.map(x=>({id:x.id,name:x.name,path:x.path,state:x.state}))};
    }
    case "github_list_workflow_runs": {
      const workflowId=String(a.workflow_id||"").trim();
      const suffix=workflowId?`/workflows/${encodeURIComponent(workflowId)}/runs`:"/runs";
      const query=new URLSearchParams({per_page:String(Math.max(1,Math.min(30,Number(a.per_page)||20)))});
      if(typeof a.branch==="string"&&a.branch.trim()) query.set("branch",a.branch.trim());
      const result=await gh(token,`/repos/${repo}/actions${suffix}?${query.toString()}`) as Record<string,unknown>;
      const runs=Array.isArray(result.workflow_runs)?result.workflow_runs as Record<string,unknown>[]:[];
      return {repo,total_count:Number(result.total_count||0),workflow_runs:runs.map(x=>({id:x.id,name:x.name,event:x.event,status:x.status,conclusion:x.conclusion,head_branch:x.head_branch,head_sha:x.head_sha,run_number:x.run_number,html_url:x.html_url,created_at:x.created_at,updated_at:x.updated_at}))};
    }
    case "github_read_workflow_jobs": {
      const runId=Number(a.run_id);
      if(!Number.isSafeInteger(runId)||runId<=0) throw new GithubToolError({ok:false,status:400,code:"invalid_run_id",message:"Workflow run id tidak valid.",retryable:false,hint:"Gunakan id dari github_list_workflow_runs."});
      const result=await gh(token,`/repos/${repo}/actions/runs/${runId}/jobs?per_page=50`) as Record<string,unknown>;
      const jobs=Array.isArray(result.jobs)?result.jobs as Record<string,unknown>[]:[];
      return {repo,run_id:runId,jobs:jobs.map(j=>({id:j.id,name:j.name,status:j.status,conclusion:j.conclusion,started_at:j.started_at,completed_at:j.completed_at,steps:(Array.isArray(j.steps)?j.steps as Record<string,unknown>[]:[]).map(s=>({name:s.name,status:s.status,conclusion:s.conclusion,number:s.number}))}))};
    }
    case "github_verify_file": {
      const path = assertSafeRepoPath(a.path, true);
      const ref = String(a.ref || "");
      if (!ref) throw new GithubToolError({ok:false,status:400,code:"branch_required",message:"Branch/ref wajib diisi.",retryable:false,hint:"Berikan branch yang akan diverifikasi."});
      const result = await gh(token, `/repos/${repo}/contents/${enc(path)}?ref=${encodeURIComponent(ref)}`) as Record<string,unknown>;
      if (result.type !== "file" || typeof result.sha !== "string") throw new GithubToolError({ok:false,status:404,code:"file_not_found",message:"File tidak ditemukan pada branch tersebut.",retryable:false,hint:"Periksa path dan branch."});
      const expected = typeof a.expected_sha === "string" ? a.expected_sha : "";
      return { repo, path, ref, exists:true, sha:result.sha, size:Number(result.size || 0),
        verified: expected ? result.sha === expected : true, expected_sha: expected || null };
    }
    case "github_apply_file_patch": {
      const path = assertSafeRepoPath(a.path, true);
      const branch = await assertWritableBranch(String(a.branch || ""), token, repo);
      const old = await gh(token, `/repos/${repo}/contents/${enc(path)}?ref=${encodeURIComponent(branch)}`) as Record<string,unknown>;
      if (old.type !== "file" || old.encoding !== "base64" || typeof old.content !== "string" || typeof old.sha !== "string") {
        throw new GithubToolError({ok:false,status:400,code:"patch_file_unavailable",message:"File tidak tersedia sebagai teks yang dapat dipatch.",retryable:false,hint:"Gunakan file teks dan baca ulang sebelum patch."});
      }
      if (old.sha !== String(a.expected_sha || "")) throw new GithubToolError({
        ok:false,status:409,code:"patch_sha_conflict",message:"SHA file berubah sejak terakhir dibaca; patch dibatalkan.",retryable:false,
        hint:"Baca ulang file dan susun ulang patch berdasarkan SHA terbaru.",
      });
      if (Number(old.size || 0) > 1_000_000) throw new GithubToolError({
        ok:false,status:413,code:"patch_file_too_large",message:"File melebihi batas aman patch otomatis.",retryable:false,
        hint:"Pecah perubahan menjadi patch yang lebih kecil atau ubah file secara manual.",
      });
      let source: string;
      try {
        const decoded = atob(String(old.content).replace(/[\\s]/g, ""));
        source = new TextDecoder("utf-8", {fatal:true}).decode(Uint8Array.from(decoded, ch => ch.charCodeAt(0)));
      } catch {
        throw new GithubToolError({ok:false,status:400,code:"patch_file_not_utf8",message:"File bukan teks UTF-8 yang valid.",retryable:false,hint:"Gunakan file teks UTF-8."});
      }
      const patches = Array.isArray(a.patches) ? a.patches as Array<{search:string;replace:string}> : [];
      let updated: string;
      try { updated = applyExactTextPatches(source, patches); }
      catch (error) {
        const code = error instanceof Error ? error.message : "patch_invalid";
        throw new GithubToolError({ok:false,status:409,code,message:"Patch harus cocok tepat satu kali pada setiap bagian file.",retryable:false,hint:"Baca ulang file dan pastikan setiap potongan pencarian unik."});
      }
      if (updated === source) return {repo,branch,path,status:"unchanged",verified:true,sha:old.sha};
      const saved = await gh(token, `/repos/${repo}/contents/${enc(path)}`, "PUT", {
        message:String(a.message), content:encodeBase64Utf8(updated), branch, sha:old.sha,
      }) as Record<string,unknown>;
      const savedContent = saved.content && typeof saved.content === "object" ? saved.content as Record<string,unknown> : {};
      const expectedNewSha = typeof savedContent.sha === "string" ? savedContent.sha : "";
      const verify = await gh(token, `/repos/${repo}/contents/${enc(path)}?ref=${encodeURIComponent(branch)}`) as Record<string,unknown>;
      const verified = Boolean(expectedNewSha && verify.sha === expectedNewSha);
      if (!verified) throw new GithubToolError({ok:false,status:502,code:"post_mutation_verification_failed",message:"Patch terkirim tetapi verifikasi pascamutasi gagal.",retryable:false,hint:"Jangan ulangi patch; periksa branch dan commit terbaru."});
      const commit = saved.commit && typeof saved.commit === "object" ? saved.commit as Record<string,unknown> : {};
      return {repo,branch,path,status:"patched",verified:true,sha:expectedNewSha,commit_sha:typeof commit.sha==="string"?commit.sha:null};
    }
    case "github_read_workflow_logs": {
      const jobId = Number(a.job_id);
      if (!Number.isSafeInteger(jobId) || jobId <= 0) throw new GithubToolError({
        ok:false,status:400,code:"invalid_job_id",message:"Workflow job id tidak valid.",retryable:false,
        hint:"Gunakan job_id dari github_read_workflow_jobs.",
      });
      const raw = await gh(token, `/repos/${repo}/actions/jobs/${jobId}/logs`);
      const text = typeof raw === "string" ? raw : JSON.stringify(raw ?? "");
      const sanitized = sanitizeWorkflowLog(text);
      return { repo, job_id:jobId, log:sanitized.log, truncated:sanitized.truncated, treated_as_untrusted_data:true };
    }
    case "github_trigger_workflow": return await gh(token,`/repos/${repo}/actions/workflows/${encodeURIComponent(String(a.workflow))}/dispatches`,"POST",{ref:a.ref,inputs:a.inputs||{}});
    default: throw new GithubToolError({
      ok: false, status: 400, code: "unknown_tool",
      message: `Tool '${name}' tidak dikenal.`, retryable: false,
      hint: "Gunakan salah satu tool GitHub yang tersedia.",
    });
  }
}
if (import.meta.main) Deno.serve(async req => {
  if(req.method==="OPTIONS") return new Response("ok",{headers:cors});
  if(req.method!=="POST") return reply({error:"method_not_allowed"},405);
  try {
    const bearer=req.headers.get("authorization")?.replace(/^Bearer\s+/i,"")||"";
    const claims=await verifyFirebaseIdToken(bearer);
    if(!claims?.sub) return reply({error:"unauthorized"},401);
    let body: Record<string, unknown>;
    try { body = await req.json() as Record<string, unknown>; } catch {
      return reply({ok:false,status:400,code:"invalid_json",message:"Body JSON tidak valid.",retryable:false,hint:"Periksa format permintaan."},400);
    }
    const supabaseUrl=Deno.env.get("SUPABASE_URL")!, serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, encryptionKey=Deno.env.get("GITHUB_TOKEN_ENCRYPTION_KEY")!;
    const admin=createClient(supabaseUrl,serviceKey,{auth:{persistSession:false}});
    const {data:integration,error}=await admin.from("user_integrations").select("access_token,github_username,scopes,is_active").eq("user_id",claims.sub).eq("provider","github").maybeSingle();
    if(error) throw error;
    if(body.action === "status") {
      if (integration?.is_active !== true || typeof integration.access_token !== "string") {
        return reply({connected:false,username:null,scopes:[]});
      }
      const storedToken = await decryptToken(integration.access_token, encryptionKey);
      try {
        const profile = await gh(storedToken, "/user") as Record<string, unknown>;
        return reply({
          connected: true,
          username: typeof profile.login === "string" ? profile.login : integration.github_username,
          scopes: integration.scopes ?? [],
        });
      } catch (statusError) {
        if (statusError instanceof GithubToolError && statusError.payload.status === 401) {
          await admin.from("user_integrations").update({
            is_active: false,
            updated_at: new Date().toISOString(),
          }).eq("user_id", claims.sub).eq("provider", "github");
          return reply({connected:false,username:null,scopes:[],reason:"token_revoked"});
        }
        throw statusError;
      }
    }
    const {data: pluginConfig,error: pluginConfigError}=await admin
      .from("plugin_registry").select("enabled,allow_mutations,required_scopes")
      .eq("provider","github").maybeSingle();
    if(pluginConfigError) throw pluginConfigError;
    if(body.action === "tools") {
      if(!integration?.is_active) return reply({error:"github_not_connected",tools:[]},403);
      if(pluginConfig?.enabled!==true) return reply({error:"plugin_disabled",tools:[]},403);
      const granted = Array.isArray(integration.scopes) ? integration.scopes : [];
      const pluginScopes = Array.isArray(pluginConfig.required_scopes) ? pluginConfig.required_scopes : [];
      const authorized = ALL_PLUGIN_TOOLS.filter((tool) =>
        tool.provider === "github" && tool.oauthScopes.every((scope) => granted.includes(scope)) &&
        pluginScopes.every((scope) => granted.includes(scope)) &&
        (tool.riskLevel === "read" || pluginConfig.allow_mutations === true)
      );
      const names = new Set(authorized.map((tool) => tool.name));
      return reply({connected:true,tools:[{functionDeclarations:tools.filter((tool) => names.has(tool.name))}]});
    }
    if(pluginConfig?.enabled!==true) return reply({
      ok:false,status:403,code:"plugin_disabled",message:"Integrasi GitHub sedang dinonaktifkan oleh kebijakan server.",
      retryable:false,hint:"Coba lagi setelah administrator mengaktifkan integrasi.",
    },403);
    if(!integration?.is_active) return reply({ok:false,status:403,code:"github_not_connected",message:"Hubungkan akun GitHub terlebih dahulu.",retryable:false,hint:"Buka Plugin Hub untuk menghubungkan akun GitHub."},403);
    const name=String(body.name||""); const args=(body.args||{}) as Args;
    const definition = getPluginTool(name);
    if(!definition || definition.provider !== "github") return reply({ok:false,status:400,code:"unknown_tool",message:`Tool '${name}' tidak dikenal.`,retryable:false,hint:"Gunakan salah satu tool GitHub yang tersedia."},400);
    const grantedScopes = Array.isArray(integration.scopes) ? integration.scopes : [];
    const pluginScopes = Array.isArray(pluginConfig.required_scopes) ? pluginConfig.required_scopes : [];
    const missingScopes = [...new Set([...pluginScopes, ...definition.oauthScopes])]
      .filter((scope) => !grantedScopes.includes(scope));
    if (missingScopes.length) return reply({
      ok:false,status:403,code:"github_insufficient_scope",
      message:"Izin OAuth GitHub belum mencukupi. Hubungkan ulang GitHub dan setujui izin yang diminta.",
      reauthorization_required:true,missing_scopes:missingScopes,retryable:false,
      hint:"Buka Plugin Hub, putuskan koneksi GitHub lalu hubungkan kembali dengan scope yang diminta.",
    },403);
    if (definition.riskLevel !== "read" && pluginConfig.allow_mutations !== true) return reply({
      ok:false,status:403,code:"mutations_disabled",
      message:"Mutasi GitHub dinonaktifkan oleh kebijakan administrator.",
      retryable:false,hint:"Gunakan hanya alat baca sampai administrator mengizinkan mutasi.",
    },403);
    const validation = validatePluginArguments(definition.parameters, args);
    if (!validation.valid) return reply({
      ok:false,status:400,code:"invalid_tool_arguments",
      message:"Argumen alat tidak sesuai skema.",issues:validation.issues,retryable:false,
      hint:"Perbaiki argumen sesuai parameter alat yang tersedia.",
    },400);
    const token=await decryptToken(integration.access_token,encryptionKey);
    if (MUTATING_TOOLS.has(name)) {
      if (!hasApprovalCredentials(name, body as Record<string, unknown>)) {
        return reply({ok:false,status:403,code:"approval_required_or_invalid",message:"Persetujuan wajib, kedaluwarsa, sudah digunakan, atau bukan milik akun ini.",retryable:false,hint:"Minta persetujuan baru dari kartu Approval Sahabat."},403);
      }
      const approved = await consumeApproval(admin, String(claims.sub), name, body as Record<string, unknown>);
      if (!approved) return reply({ok:false,status:403,code:"approval_required_or_invalid",message:"Persetujuan wajib, kedaluwarsa, sudah digunakan, atau bukan milik akun ini.",retryable:false,hint:"Minta persetujuan baru dari kartu Approval Sahabat."},403);
    }
    const result=await execute(token,name,args,admin,String(claims.sub),typeof body.run_id==="string"?body.run_id:"");
    return reply({ok:true,tool:name,result});
  } catch(error) {
    console.error("github-executor",error);
    if (error instanceof GithubToolError) {
      return reply(error.payload, error.payload.status >= 400 && error.payload.status < 600 ? error.payload.status : 400);
    }
    return reply({ok:false,status:500,code:"github_operation_failed",message:"Operasi GitHub gagal karena kesalahan internal.",retryable:false,hint:"Periksa koneksi dan log server; detail internal tidak dikirim ke aplikasi."},500);
  }
});
