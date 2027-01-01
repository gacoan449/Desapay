export function resolvePluginFunction(name: string): string {
  if (name === "web_search") return "web-search";
  if (name.startsWith("google_")) return "google-executor";
  if (name.startsWith("supabase_")) return "supabase-user-connector";
  return "github-executor";
}
