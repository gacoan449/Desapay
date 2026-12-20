"use strict";

// Safe, explicit backfill for existing Firebase Auth accounts.
// Dry-run by default. Apply only with --apply and the exact confirmation value.
// Run from the repository root or functions directory; credentials must use ADC.
const admin = require("firebase-admin");
const {withSupabaseAuthenticatedRole} = require("./supabase_role_claims");

async function main() {
  const expectedProject = process.env.DESAPAY_FIREBASE_PROJECT_ID;
  const apply = process.argv.includes("--apply");
  const confirmation = process.env.DESAPAY_CONFIRM_SUPABASE_ROLE_BACKFILL;
  if (!expectedProject) throw new Error("DESAPAY_FIREBASE_PROJECT_ID wajib diisi.");
  if (apply && confirmation !== "I_CONFIRM_SUPABASE_ROLE_BACKFILL") {
    throw new Error("Apply memerlukan DESAPAY_CONFIRM_SUPABASE_ROLE_BACKFILL=I_CONFIRM_SUPABASE_ROLE_BACKFILL.");
  }
  admin.initializeApp({
    credential: admin.credential.applicationDefault(),
    projectId: expectedProject,
  });
  if (admin.app().options.projectId !== expectedProject) {
    throw new Error("Firebase project tidak cocok dengan DESAPAY_FIREBASE_PROJECT_ID.");
  }

  let pageToken;
  let scanned = 0;
  let alreadyCorrect = 0;
  let wouldUpdate = 0;
  let updated = 0;
  do {
    const page = await admin.auth().listUsers(1000, pageToken);
    for (const listedUser of page.users) {
      scanned++;
      const claims = listedUser.customClaims || {};
      if (claims.role === "authenticated") {
        alreadyCorrect++;
        continue;
      }
      wouldUpdate++;
      if (apply) {
        // Re-read immediately before writing so recent adminRole changes are not
        // overwritten by the earlier listUsers page snapshot.
        const currentUser = await admin.auth().getUser(listedUser.uid);
        const currentClaims = currentUser.customClaims || {};
        if (currentClaims.role === "authenticated") {
          alreadyCorrect++;
          wouldUpdate--;
          continue;
        }
        // Preserve every existing custom claim, including adminRole and TOTP evidence.
        await admin.auth().setCustomUserClaims(
          listedUser.uid,
          withSupabaseAuthenticatedRole(currentClaims),
        );
        updated++;
      }
    }
    pageToken = page.pageToken;
  } while (pageToken);

  process.stdout.write(JSON.stringify({
    projectId: expectedProject,
    mode: apply ? "APPLY" : "DRY_RUN",
    scanned,
    alreadyCorrect,
    wouldUpdate,
    updated,
  }) + "\n");
  await admin.app().delete();
}

if (require.main === module) {
  main().catch((error) => {
    process.stderr.write(String(error.message || error) + "\n");
    process.exitCode = 1;
  });
}

module.exports = {main};
