import { lookup } from "node:dns/promises";
import net from "node:net";

// Server-side fetches of URLs chosen by a model or a web page must not reach internal
// networks (cloud metadata, loopback, private ranges). This guard checks every address,
// and every redirect hop, before connecting.

function isPrivateAddress(addr: string): boolean {
  const version = net.isIP(addr);
  if (version === 4) {
    const [a, b] = addr.split(".").map(Number);
    return (
      a === 0 || a === 10 || a === 127 ||
      (a === 169 && b === 254) ||
      (a === 172 && b >= 16 && b <= 31) ||
      (a === 192 && b === 168) ||
      (a === 100 && b >= 64 && b <= 127) ||
      a >= 224
    );
  }
  if (version === 6) {
    const lower = addr.toLowerCase();
    if (lower === "::" || lower === "::1") return true;
    if (lower.startsWith("::ffff:")) return isPrivateAddress(lower.slice(7));
    return /^f[cd]/.test(lower) || /^fe[89ab]/.test(lower); // fc00::/7, fe80::/10
  }
  return true; // not an IP literal: treat as unsafe, callers resolve names first
}

export async function assertPublicUrl(url: URL): Promise<void> {
  if (url.protocol !== "http:" && url.protocol !== "https:") {
    throw new Error("Only http and https URLs can be fetched");
  }
  const host = url.hostname.replace(/^\[|\]$/g, "");
  if (net.isIP(host)) {
    if (isPrivateAddress(host)) throw new Error("Blocked: private or internal address");
    return;
  }
  const addresses = await lookup(host, { all: true, verbatim: true });
  if (addresses.some((a) => isPrivateAddress(a.address))) {
    throw new Error("Blocked: host resolves to a private or internal address");
  }
}

const REDIRECT_CODES = new Set([301, 302, 303, 307, 308]);

// GET-only fetch that re-checks every redirect target. Redirects are followed manually.
export async function safeFetch(input: string | URL, init: RequestInit = {}, maxRedirects = 5): Promise<Response> {
  let current = new URL(input);
  for (let hop = 0; hop <= maxRedirects; hop++) {
    await assertPublicUrl(current);
    const response = await fetch(current, { ...init, redirect: "manual" });
    const location = response.headers.get("location");
    if (REDIRECT_CODES.has(response.status) && location) {
      current = new URL(location, current);
      continue;
    }
    return response;
  }
  throw new Error("Too many redirects");
}
