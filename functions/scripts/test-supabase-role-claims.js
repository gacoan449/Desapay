"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const {withSupabaseAuthenticatedRole} = require("./supabase_role_claims");

test("sets the Supabase database role without replacing business admin claims", () => {
  const result = withSupabaseAuthenticatedRole({
    admin: true,
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
    customFlag: "preserved",
  });
  assert.equal(result.role, "authenticated");
  assert.equal(result.adminRole, "super_admin");
  assert.equal(result.admin, true);
  assert.deepEqual(result.firebase, {sign_in_second_factor: "totp"});
  assert.equal(result.customFlag, "preserved");
});

test("normalizes a conflicting database role claim but preserves other claims", () => {
  const result = withSupabaseAuthenticatedRole({role: "anon", adminRole: "cs"});
  assert.equal(result.role, "authenticated");
  assert.equal(result.adminRole, "cs");
});

test("rejects non-object custom claims", () => {
  assert.throws(() => withSupabaseAuthenticatedRole(null), TypeError);
  assert.throws(() => withSupabaseAuthenticatedRole([]), TypeError);
});
