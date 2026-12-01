/**
 * Canonical public base URL for links the Worker publishes.
 *
 * There is intentionally no request-origin fallback. The upload proxy reaches
 * the Worker through workers.dev, which is neither claimed by the APK's App
 * Links filter nor reliable for large responses (INF-02). A missing or bad
 * PUBLIC_BASE_URL must fail the publication instead of returning a link that
 * opens in a browser.
 *
 * System.Uri-like normalization is intentionally not used: `https:\\host` or
 * `https://@host` must not be silently accepted and preserved in the returned
 * URL. Returns null when the configured value is not a canonical root HTTPS
 * origin; callers decide how to fail closed.
 */
export function publicBaseUrl(configured: string | undefined): string | null {
  if (typeof configured !== "string" || configured.length === 0) return null;
  if (configured !== configured.trim()) return null;
  if (configured.includes("\\") || configured.includes("@")) return null;
  if (!/^https:\/\/[^/?#]+\/?$/.test(configured)) return null;

  let parsed: URL;
  try {
    parsed = new URL(configured);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:") return null;
  if (parsed.username !== "" || parsed.password !== "") return null;
  if (parsed.port !== "") return null;
  if (parsed.pathname !== "/" || parsed.search !== "" || parsed.hash !== "") {
    return null;
  }
  return parsed.origin;
}
