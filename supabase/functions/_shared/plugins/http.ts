export function fetchWithTimeout(
  url: string | URL,
  init: RequestInit = {},
  timeoutMs = 15_000,
): Promise<Response> {
  const timeoutSignal = AbortSignal.timeout(timeoutMs);
  const signal = init.signal
    ? AbortSignal.any([init.signal, timeoutSignal])
    : timeoutSignal;

  return fetch(url, { ...init, signal });
}

export function escapeDriveQueryTerm(term: string): string {
  return term
    .replace(/[\0-\x1f\x7f]/g, "")
    .replace(/\\/g, "\\\\")
    .replace(/'/g, "\\'");
}

export function dynamicRedirectUri(
  supabaseUrl: string,
  fnName: string,
): string {
  const base = supabaseUrl.trim().replace(/\/+$/, "");
  const cleanFn = fnName.trim().replace(/^\/+|\/+$/g, "");
  return `${base}/functions/v1/${cleanFn}`;
}
