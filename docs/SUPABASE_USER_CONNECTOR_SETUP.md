# Supabase OAuth user connector setup

This connector uses the official Supabase OAuth integration flow. Users authorize their own Supabase account; DesaPay never asks them to paste a Personal Access Token.

## 1. OAuth app registration

Create one OAuth app in the DesaPay publisher organization in Supabase:

- Dashboard: https://supabase.com/dashboard/org/_/apps
- App name: DesaPay Supabase Connector
- Website: https://gaco449.github.io/Desapay/ (replace with the public DesaPay landing page if different)
- Redirect URL: https://sukqrxsolvukqunrurfw.supabase.co/functions/v1/supabase-user-connector

Request only these scopes:
- Projects: Read
- Database: Read

Do not request Database: Write, Secrets, Auth, Edge Functions, or Organization scopes for this read-only connector. The OAuth app is owned by the publisher organization; each end user authorizes access to their own Supabase organization/projects.

## 2. Main DesaPay Edge Function secrets

In the MAIN DesaPay project, add:

- CONNECTOR_STORE_URL: https://njrbexnnllmwipxoezkx.supabase.co
- CONNECTOR_STORE_SERVICE_ROLE_KEY: the server-side service role/secret key from the separate connector-vault project only
- CONNECTOR_TOKEN_ENCRYPTION_KEY: a fresh random 32-byte key, 64 hexadecimal characters
- SUPABASE_OAUTH_CLIENT_ID: OAuth app client ID from the publisher organization's OAuth Apps page
- SUPABASE_OAUTH_CLIENT_SECRET: OAuth app client secret from that same page
- SUPABASE_OAUTH_REDIRECT_URI: https://sukqrxsolvukqunrurfw.supabase.co/functions/v1/supabase-user-connector

Never put these values in Flutter, GitHub source, APK build arguments, or chat. Enter them only in the Supabase Dashboard secrets UI. Do not use the DesaPay production service-role key for the vault.

Main project secrets page:
https://supabase.com/dashboard/project/sukqrxsolvukqunrurfw/settings/functions

Vault project:
https://supabase.com/dashboard/project/njrbexnnllmwipxoezkx/settings/functions

## 3. Vault database

The separate vault project stores only per-user encrypted OAuth token bundles and short-lived OAuth state/PKCE verifier records. RLS is enabled; anon and authenticated roles have no access; only service_role is granted access.

SQL schema: docs/sql/supabase_connector_vault_schema.sql

## 4. User flow

1. User taps Connect Supabase in Plugin Hub.
2. DesaPay backend creates state and PKCE values and redirects to Supabase OAuth consent.
3. Supabase returns the user to the fixed Edge Function callback.
4. Backend validates one-time state, exchanges the authorization code using the server-side client secret and PKCE verifier, then encrypts access/refresh tokens in the separate vault.
5. User selects one of their authorized projects.
6. AI tools use the user's OAuth grant and the Supabase Management API read-only SQL endpoint. Queries are limited to SELECT and 200 rows.
7. User can revoke the connection from Plugin Hub; they can also revoke the OAuth grant in Supabase account/org settings.

Access tokens are refreshed server-side. OAuth secrets and user tokens never enter the APK or AI prompt.

## Important limitations

- Supabase OAuth app creation and its client credentials are a one-time publisher setup step that must be completed in the Supabase Dashboard.
- The database read-only SQL Management API endpoint is documented as experimental/beta by Supabase.
- End-to-end connection cannot be verified until the OAuth app is created and the six secrets above are entered in the main project's Edge Function secrets.
