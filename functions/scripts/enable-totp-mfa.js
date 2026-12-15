"use strict";

// Explicitly enable native TOTP MFA for this Firebase Authentication project.
// Requires Firebase Authentication with Identity Platform and Admin SDK ADC.
// This script changes project-level Auth configuration only.

const admin = require("firebase-admin");

async function main() {
  const expectedProject = process.env.DESAPAY_FIREBASE_PROJECT_ID;
  const confirmation = process.env.DESAPAY_CONFIRM_TOTP_MFA_ENABLE;

  if (!expectedProject || confirmation !== "I_CONFIRM_ENABLE_TOTP_MFA") {
    throw new Error(
      "Set DESAPAY_FIREBASE_PROJECT_ID and " +
      "DESAPAY_CONFIRM_TOTP_MFA_ENABLE=I_CONFIRM_ENABLE_TOTP_MFA.",
    );
  }

  admin.initializeApp({
    credential: admin.credential.applicationDefault(),
    projectId: expectedProject,
  });

  if (admin.app().options.projectId !== expectedProject) {
    throw new Error("Firebase project tidak cocok dengan DESAPAY_FIREBASE_PROJECT_ID.");
  }

  await admin.auth().projectConfigManager().updateProjectConfig({
    multiFactorConfig: {
      providerConfigs: [{
        state: "ENABLED",
        totpProviderConfig: { adjacentIntervals: 1 },
      }],
    },
  });

  process.stdout.write(
    "Provider TOTP MFA berhasil diaktifkan untuk project " +
    expectedProject + ". Tidak ada role pengguna yang diubah.\n",
  );
  await admin.app().delete();
}

main().catch((error) => {
  process.stderr.write(String(error.code || error.message || error) + "\n");
  process.exitCode = 1;
});
