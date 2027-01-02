import { verifyFirebaseIdToken } from "./firebase_jwt.ts";

export function extractBearerToken(authorization: string | null): string {
  return authorization?.replace(/^Bearer\s+/i, "") ?? "";
}

export async function firebaseAuthGate(
  request: Request,
  projectId: string,
  fetcher: typeof fetch = fetch,
): Promise<{ claims: Record<string, unknown> | null; response: Response | null }> {
  const token = extractBearerToken(request.headers.get("authorization"));
  if (!token) {
    return {
      claims: null,
      response: Response.json({ error: "unauthorized" }, { status: 401, headers: { "cache-control": "no-store" } }),
    };
  }
  const claims = await verifyFirebaseIdToken(token, { projectId, fetcher });
  if (!claims) {
    return {
      claims: null,
      response: Response.json({ error: "unauthorized" }, { status: 401, headers: { "cache-control": "no-store" } }),
    };
  }
  return { claims, response: null };
}
