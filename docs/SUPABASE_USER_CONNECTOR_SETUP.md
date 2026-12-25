Supabase user connector setup

1. Create a separate Supabase project in a separate account for the connector vault. Do not use the DesaPay production project.
2. Run the SQL in supabase/migrations/20261225190000_create_user_supabase_connector_vault.sql in that vault project's SQL Editor.
3. Add these Edge Function secrets to the DESAPAY backend project:
- CONNECTOR_STORE_URL: URL of the separate vault project.
- CONNECTOR_STORE_SERVICE_ROLE_KEY: service_role/secret key of the separate vault project; server-side only.
- CONNECTOR_TOKEN_ENCRYPTION_KEY: random 32-byte key encoded as 64 hex characters (or base64 for 32 bytes).

Users connect their own Supabase project using their own Supabase Personal Access Token and project ref. The backend validates it against the official hosted Supabase MCP server and stores it encrypted in the separate vault. Initial access is project-scoped and read-only. Only SELECT and schema inspection are exposed; writes and migrations are disabled in this first stage.

Never put these secrets in Flutter, GitHub source, APK build arguments, or chat. Do not use the DesaPay production service-role key.