import { createWrite, deleteWrite, firestoreDocumentName, updateWrite } from "./firestore_rest.ts";

Deno.test("Firestore REST document names use resource paths, not HTTPS URLs", () => {
  const expected = "projects/desapay-staging/databases/(default)/documents/game_daily/user_20261223_daily_checkin";
  if (firestoreDocumentName("game_daily", "user_20261223_daily_checkin") !== expected) {
    throw new Error("Firestore document name must be a resource path");
  }
  if (createWrite("game_daily", "user_20261223_daily_checkin", {}).update.name !== expected) {
    throw new Error("createWrite must use a Firestore resource path");
  }
  if (updateWrite("game_daily", "user_20261223_daily_checkin", {}, "2026-12-23T00:00:00Z").update.name !== expected) {
    throw new Error("updateWrite must use a Firestore resource path");
  }
  if (deleteWrite("game_daily", "user_20261223_daily_checkin", "2026-12-23T00:00:00Z").delete !== expected) {
    throw new Error("deleteWrite must use a Firestore resource path");
  }
});
