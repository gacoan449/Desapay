# Firebase Cloud Functions retirement

The application business backend is implemented by Supabase Edge Functions.
Firebase remains limited to Authentication, Firestore data/rules, and FCM
integration. The legacy Firebase Functions source tree is retired.

Operational Firebase Admin SDK utilities are retained separately in
`scripts/firebase-admin/`. Firestore emulator tests and PostgreSQL integration
tests are retained under `tests/firestore/` and `tests/postgres/`.

No Firebase Functions source package or deployment workflow is part of the
active application build.
