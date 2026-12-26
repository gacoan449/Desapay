export function isAllowedNotificationPublisher(claims: Record<string, unknown>): boolean {
  const role = claims.adminRole;
  if (role !== "marketing" && role !== "ops" && role !== "super_admin") return false;
  const firebase = claims.firebase && typeof claims.firebase === "object"
    ? claims.firebase as Record<string, unknown> : {};
  return firebase.sign_in_second_factor === "totp";
}

export function isIdempotencyConflict(errorCode: unknown): boolean {
  return errorCode === "23505";
}
