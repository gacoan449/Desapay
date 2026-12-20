"use strict";

// Supabase reserves the JWT "role" claim for PostgreSQL role selection.
// Keep business authorization in the separate "adminRole" claim.
function withSupabaseAuthenticatedRole(customClaims = {}) {
  if (!customClaims || typeof customClaims !== "object" || Array.isArray(customClaims)) {
    throw new TypeError("Firebase custom claims must be an object.");
  }
  return {...customClaims, role: "authenticated"};
}

module.exports = {withSupabaseAuthenticatedRole};
