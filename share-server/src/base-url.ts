/**
 * Canonical public base URL for links the Worker publishes.
 *
 * PUBLIC_BASE_URL is validated by the release guard, but a bad deployment
 * value must never create a broken share link. System.Uri-like normalization
 * is intentionally not used: `https:\\host` or `https://@host` must not be
 * silently accepted and preserved in the returned URL.
 */
export function publicBaseUrl(configured: string | undefined, requestOrigin: string): string {
  const fallback = requestOrigin.replace(/\/+$/, "");
  if (typeof configured !== "string" || configured.length === 0) return fallback;
  if (configured !== configured.trim()) return fallback;
  if (configured.includes("\\") || configured.includes("@")) return fallback;
  if (!/^https:\/\/[^/?#]+\/?$/.test(configured)) return fallback;

  let parsed: URL;
  try {
    parsed = new URL(configured);
  } catch {
    return fallback;
  }
  if (parsed.protocol !== "https:") return fallback;
  if (parsed.username !== "" || parsed.password !== "") return fallback;
  if (parsed.port !== "") return fallback;
  if (parsed.pathname !== "/" || parsed.search !== "" || parsed.hash !== "") {
    return fallback;
  }
  return parsed.origin;
}
