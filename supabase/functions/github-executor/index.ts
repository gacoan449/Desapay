import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";

type Args = Record<string, string | number | boolean | undefined>;
const cors = {"Access-Control-Allow-Origin":"*", "Access-Control-Allow-Headers":"authorization, apikey, content-type", "Access-Control-Allow-Methods":"POST, OPTIONS", "Content-Type":"application/json"};
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers:cors});
const tools = [
  {name:"github_list_repos",description:"List repositories accessible to the connected GitHub user.",parameters:{type:"OBJECT",properties:{visibility:{type:"STRING",enum:["all","public","private"]},per_page:{type:"INTEGER"}},required:[]}},
  {name:"github_list_files",description:"List exact file and folder paths in a repository. Omit path to list the repository root, or provide a folder path. Use this before reading files; never guess paths.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},path:{type:"STRING"},ref:{type:"STRING"}},required:["repo"]}},
  {name:"github_read_file",description:"Read a UTF-8 text file using its exact path. Use github_list_files first; do not use this tool on folders or binary files.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},path:{type:"STRING"},ref:{type:"STRING"}},required:["repo","path"]}},
  {name:"github_create_or_update_file",description:"Create or update a UTF-8 file on a branch. Existing files are read first to obtain SHA.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},path:{type:"STRING"},content:{type:"STRING"},message:{type:"STRING"},branch:{type:"STRING"}},required:["repo","path","content","message"]}},
  {name:"github_create_branch",description:"Create a branch from an existing base branch.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},branch:{type:"STRING"},base:{type:"STRING"}},required:["repo","branch"]}},
  {name:"github_create_pr",description:"Create a pull request.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},title:{type:"STRING"},body:{type:"STRING"},head:{type:"STRING"},base:{type:"STRING"}},required:["repo","title","head","base"]}},
  {name:"github_trigger_workflow",description:"Dispatch a GitHub Actions workflow by filename or ID.",parameters:{type:"OBJECT",properties:{repo:{type:"STRING"},workflow:{type:"STRING"},ref:{type:"STRING"},inputs:{type:"OBJECT"}},required:["repo","workflow","ref"]}},
];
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
async function gh(token: string, path: string, method = "GET", body?: unknown) {
  const res = await fetch("https://api.github.com" + path, {method, headers:{Authorization:`Bearer ${token}`,Accept:"application/vnd.github+json","X-GitHub-Api-Version":"2022-11-28","Content-Type":"application/json"}, ...(body === undefined ? {} : {body:JSON.stringify(body)})});
  const raw = await res.text();
  let data: unknown = null;
  try { data = raw ? JSON.parse(raw) : null; } catch { data = raw; }
  if (!res.ok) throw new Error(`github_api_${res.status}: ${typeof data === "object" && data && "message" in data ? (data as {message:string}).message : "request_failed"}`);
  return data;
}
const enc = (s: string) => s.split("/").map(encodeURIComponent).join("/");
async function execute(token: string, name: string, a: Args): Promise<unknown> {
  const repo = String(a.repo ?? "");
  if (name !== "github_list_repos" && !/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repo)) throw new Error("invalid_repo");
  switch(name) {
    case "github_list_repos": return await gh(token, `/user/repos?per_page=${Math.min(100,Math.max(1,Number(a.per_page)||30))}&visibility=${encodeURIComponent(String(a.visibility||"all"))}&sort=updated`);
    case "github_list_files": {
      const path = String(a.path ?? "").trim().split("/").filter(Boolean).join("/");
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
      const path = String(a.path ?? "").trim().split("/").filter(Boolean).join("/");
      if (!path) throw new Error("github_path_required_use_github_list_files_for_root");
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
        throw new Error("github_path_is_not_a_file_use_github_list_files");
      }
      const data = result as Record<string,unknown>;
      if (data.encoding !== "base64" || typeof data.content !== "string" || !data.content.trim()) {
        throw new Error(typeof data.size === "number" && data.size > 0
          ? "github_file_content_unavailable_or_too_large"
          : "github_file_content_empty");
      }
      let bytes: Uint8Array;
      try {
        const encoded = String(data.content).replaceAll(" ", "").replaceAll("\n", "").replaceAll("\r", "").replaceAll("\t", "");
        const decoded = atob(encoded);
        bytes = Uint8Array.from(decoded, c=>c.charCodeAt(0));
      } catch {
        throw new Error("github_file_base64_invalid");
      }
      let content: string;
      try {
        content = new TextDecoder("utf-8", {fatal:true}).decode(bytes);
      } catch {
        throw new Error("github_binary_file_not_supported_use_github_list_files");
      }
      return {path:data.path,sha:data.sha,encoding:data.encoding,size:data.size,content};
    }
    case "github_create_or_update_file": {
      const path=String(a.path||""); const branch=a.branch ? String(a.branch) : undefined;
      let sha: string|undefined;
      try { const old=await gh(token,`/repos/${repo}/contents/${enc(path)}${branch?"?ref="+encodeURIComponent(branch):""}`) as Record<string,unknown>; if(typeof old.sha==="string") sha=old.sha; } catch(e) { if(!(e instanceof Error && e.message.startsWith("github_api_404"))) throw e; }
      const payload: Record<string,unknown>={message:String(a.message),content:btoa(Array.from(new TextEncoder().encode(String(a.content)),b=>String.fromCharCode(b)).join(""))};
      if(sha) payload.sha=sha; if(branch) payload.branch=branch;
      return await gh(token,`/repos/${repo}/contents/${enc(path)}`,"PUT",payload);
    }
    case "github_create_branch": {
      const base=String(a.base||"main"); const ref=await gh(token,`/repos/${repo}/git/ref/heads/${encodeURIComponent(base)}`) as Record<string,unknown>;
      const object=ref.object as Record<string,unknown>;
      return await gh(token,`/repos/${repo}/git/refs`,"POST",{ref:`refs/heads/${String(a.branch)}`,sha:object.sha});
    }
    case "github_create_pr": return await gh(token,`/repos/${repo}/pulls`,"POST",{title:a.title,body:a.body||"",head:a.head,base:a.base});
    case "github_trigger_workflow": return await gh(token,`/repos/${repo}/actions/workflows/${encodeURIComponent(String(a.workflow))}/dispatches`,"POST",{ref:a.ref,inputs:a.inputs||{}});
    default: throw new Error("unknown_github_tool");
  }
}
Deno.serve(async req => {
  if(req.method==="OPTIONS") return new Response("ok",{headers:cors});
  if(req.method!=="POST") return reply({error:"method_not_allowed"},405);
  try {
    const bearer=req.headers.get("authorization")?.replace(/^Bearer\s+/i,"")||"";
    const claims=await verifyFirebaseIdToken(bearer);
    if(!claims?.sub) return reply({error:"unauthorized"},401);
    const body=await req.json();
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
        const message = statusError instanceof Error ? statusError.message : "github_status_failed";
        if (message.startsWith("github_api_401")) {
          await admin.from("user_integrations").update({
            is_active: false,
            updated_at: new Date().toISOString(),
          }).eq("user_id", claims.sub).eq("provider", "github");
          return reply({connected:false,username:null,scopes:[],reason:"token_revoked"});
        }
        throw statusError;
      }
    }
    if(body.action === "tools") {
      if(!integration?.is_active) return reply({error:"github_not_connected",tools:[]},403);
      return reply({connected:true,tools:[{functionDeclarations:tools}]});
    }
    if(!integration?.is_active) return reply({error:"github_not_connected",message:"Hubungkan akun GitHub terlebih dahulu."},403);
    const token=await decryptToken(integration.access_token,encryptionKey);
    const name=String(body.name||""); const args=(body.args||{}) as Args;
    if(!tools.some(t=>t.name===name)) return reply({error:"unknown_tool"},400);
    const result=await execute(token,name,args);
    return reply({ok:true,tool:name,result});
  } catch(error) {
    console.error("github-executor",error);
    const message=error instanceof Error?error.message:"request_failed";
    return reply({error:"github_operation_failed",message},400);
  }
});
