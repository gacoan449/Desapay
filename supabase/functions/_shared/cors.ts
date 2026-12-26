const DEFAULT_ALLOWED_ORIGINS = [
  "https://desapay-9918f.web.app",
  "https://desapay-9918f.firebaseapp.com",
  "https://desapay.web.app",
  "https://desapay.firebaseapp.com",
  "https://gacoan449.github.io",
].join(",");

function allowedOrigins(): Set<string> {
  const configured = Deno.env.get("ADMIN_ALLOWED_ORIGINS") || DEFAULT_ALLOWED_ORIGINS;
  return new Set(
    configured
      .split(",")
      .map((origin) => origin.trim())
      .filter(Boolean),
  );
}

export function buildCorsHeaders(origin?: string | null): Headers {
  const headers = new Headers({
    "content-type": "application/json",
    "cache-control": "no-store",
    "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
    "access-control-allow-methods": "POST, OPTIONS",
    "vary": "Origin",
  });
  if (origin && allowedOrigins().has(origin)) {
    headers.set("access-control-allow-origin", origin);
  }
  return headers;
}

export function corsPreflightResponse(request: Request): Response {
  return new Response("ok", {
    status: 200,
    headers: buildCorsHeaders(request.headers.get("origin")),
  });
}

export function withCorsJson(request: Request, value: unknown, status = 200): Response {
  return Response.json(value, {
    status,
    headers: buildCorsHeaders(request.headers.get("origin")),
  });
}

export function attachCors(request: Request, response: Response): Response {
  const headers = buildCorsHeaders(request.headers.get("origin"));
  response.headers.forEach((value, key) => {
    const lower = key.toLowerCase();
    if (!lower.startsWith("access-control-") && lower !== "vary") {
      headers.set(key, value);
    }
  });
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}
