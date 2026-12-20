# Firebase JWT role claim for Supabase

Supabase Data API selects its PostgreSQL role from the Firebase ID token's top-level
`role` claim. DesaPay must use `role: "authenticated"` for Firebase users who call
Supabase. This is separate from the business authorization claim `adminRole`.

## Existing accounts

Run from `functions/` with Application Default Credentials for the intended Firebase
project. The script is dry-run by default and does not change accounts:

```sh
export DESAPAY_FIREBASE_PROJECT_ID=desapay-9918f
node scripts/backfill-supabase-authenticated-role.js
```

Review the counts and project ID. Only then apply:

```sh
export DESAPAY_CONFIRM_SUPABASE_ROLE_BACKFILL=I_CONFIRM_SUPABASE_ROLE_BACKFILL
node scripts/backfill-supabase-authenticated-role.js --apply
```

The script enumerates Firebase Authentication accounts, preserves existing custom
claims (including `adminRole` and Firebase MFA evidence), and sets only the top-level
Supabase database role claim. It does not modify Firestore documents, Firestore Rules,
Supabase grants, RLS policies, or IAM.

After claims are changed, users must obtain a fresh Firebase ID token (for example,
sign out and sign in again, or force-refresh the ID token) before retrying Supabase.

## Future role provisioning

The existing trusted Super Admin bootstrap and `adminSetRole` claim provisioning paths
also set `role: "authenticated"`. If accounts are created outside those paths, rerun
the guarded backfill after account creation. No Firebase Auth trigger is added here:
that would introduce another deployed Cloud Function and its associated billing /
deployment dependency.
