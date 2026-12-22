type Claims = Record<string, unknown>;
export function hasFinanceTotpClaims(claims: Claims): boolean {
  const role=typeof claims.adminRole==="string"?claims.adminRole:"";
  const firebase=claims.firebase&&typeof claims.firebase==="object"?claims.firebase as Record<string,unknown>:{};
  return (role==="finance"||role==="super_admin")&&firebase.sign_in_second_factor==="totp";
}
export function validAdminIdempotencyKey(value: unknown): value is string {
  return typeof value==="string"&&/^[A-Za-z0-9_-]{16,128}$/.test(value);
}
