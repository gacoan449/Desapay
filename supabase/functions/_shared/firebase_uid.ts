import { verifyFirebaseIdToken } from "./firebase_jwt.ts";

// register-device and unregister-device run with verify_jwt off, so the RS256
// signature must be verified here. Never trust decoded claims on their own.
export async function firebaseUidFromVerifiedRequest(request: Request): Promise<string | null> {
  const token = request.headers.get("authorization")?.match(/^Bearer\s+(.+)$/i)?.[1] || "";
  const claims = await verifyFirebaseIdToken(token);
  return claims?.sub ?? null;
}
