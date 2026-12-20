import { verifyFirebaseIdToken } from "./firebase_jwt.ts";

export async function firebaseAuthGate(
  request: Request,
  projectId: string,
  fetcher: typeof fetch = fetch,
): Promise<{ claims: Record<string, unknown> | null; response: Response | null }> {
  const match = request.headers.get("authorization")?.match(/^Bearer\\s+(.+)$/i);
  if (!match) {
    return {
      claims: null,
      response: Response.json({ error: "unauthorized" }, { status: 401, headers: { "cache-control": "no-store" } }),
    };
  }
  const claims = await verifyFirebaseIdToken(match[1], { projectId, fetcher });
  if (!claims) {
    return {
      claims: null,
      response: Response.json({ error: "unauthorized" }, { status: 401, headers: { "cache-control": "no-store" } }),
    };
  }
  return { claims, response: null };
}
