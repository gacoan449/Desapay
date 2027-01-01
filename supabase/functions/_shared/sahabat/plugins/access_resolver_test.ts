import { assertEquals } from "jsr:@std/assert@1";
import { resolveToolProviderAccess } from "./access_resolver.ts";

Deno.test("access resolver binds integrations to the caller-owned provider and registry kill switch", () => {
  const result = resolveToolProviderAccess(
    [
      { provider: "github", is_active: true, access_token: "encrypted", scopes: ["repo", "read:user"] },
      { provider: "google_gmail", is_active: false, access_token: "encrypted", scopes: ["https://www.googleapis.com/auth/gmail.readonly"] },
    ],
    [
      { provider: "github", enabled: true, allow_mutations: true, required_scopes: [] },
      { provider: "google_gmail", enabled: true, allow_mutations: false, required_scopes: [] },
      { provider: "google_drive", enabled: false, allow_mutations: false, required_scopes: [] },
      { provider: "google_calendar", enabled: true, allow_mutations: false, required_scopes: [] },
      { provider: "supabase_user", enabled: true, allow_mutations: false, required_scopes: [] },
    ],
    { connected: false },
  );
  assertEquals(result.github?.connected, true);
  assertEquals(result.github?.accountOwned, true);
  assertEquals(result.github?.allowMutations, true);
  assertEquals(result.google_gmail?.connected, false);
  assertEquals(result.google_drive?.enabled, false);
  assertEquals(result.google_calendar?.accountOwned, false);
  assertEquals(result.supabase?.accountOwned, false);
});

Deno.test("Supabase requires a verified connection, read scope, and selected project", () => {
  const registry = [{ provider: "supabase_user", enabled: true, allow_mutations: true, required_scopes: [] }];
  const noProject = resolveToolProviderAccess([], registry, {
    connected: true, database_read: true, project_ref: null, granted_scopes: ["database:read"],
  });
  assertEquals(noProject.supabase?.accountOwned, true);
  assertEquals(noProject.supabase?.connected, false);
  assertEquals(noProject.supabase?.unavailableReason, "project_not_selected");
  const ready = resolveToolProviderAccess([], registry, {
    connected: true, database_read: true, project_ref: "abcdefghijklmnopqrst", granted_scopes: ["database:read"],
  });
  assertEquals(ready.supabase?.connected, true);
});

Deno.test("legacy Supabase token without scope metadata remains read-probe eligible", () => {
  const registry = [{ provider: "supabase_user", enabled: true, allow_mutations: false, required_scopes: [] }];
  const result = resolveToolProviderAccess([], registry, {
    connected: true, project_ref: "abcdefghijklmnopqrst", granted_scopes: [], scope_verified: false, database_read: false,
  });
  assertEquals(result.supabase?.connected, true);
  assertEquals(result.supabase?.scopeVerified, false);
  assertEquals(result.supabase?.unavailableReason, undefined);
});
Deno.test("provider state distinguishes not connected, disabled, and failed verification", () => {
  const registry = [
    { provider: "github", enabled: true, allow_mutations: true, required_scopes: [] },
    { provider: "google_gmail", enabled: false, allow_mutations: false, required_scopes: [] },
  ];
  const noConnection = resolveToolProviderAccess([], registry, null);
  assertEquals(noConnection.github?.verificationStatus, "not_connected");
  assertEquals(noConnection.google_gmail?.verificationStatus, "disabled");
  const failed = resolveToolProviderAccess([], registry, null, { integrations: true });
  assertEquals(failed.github?.verificationStatus, "verification_failed");
  assertEquals(failed.google_gmail?.verificationStatus, "disabled");
});

Deno.test("Web Search is offered only when registry and server provider secret are configured",()=>{const rows=[{provider:"web_search",enabled:true,allow_mutations:false}];const missing=resolveToolProviderAccess([],rows,null,{},false);assertEquals(missing.web_search?.enabled,true);assertEquals(missing.web_search?.connected,false);const ready=resolveToolProviderAccess([],rows,null,{},true);assertEquals(ready.web_search?.connected,true);assertEquals(ready.web_search?.accountOwned,true);const disabled=resolveToolProviderAccess([],[{provider:"web_search",enabled:false}],null,{},true);assertEquals(disabled.web_search?.enabled,false);assertEquals(disabled.web_search?.connected,true)});
