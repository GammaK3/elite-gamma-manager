export function safeRedirectPath(candidate: string, origin: string) {
  try {
    const url = new URL(candidate, origin);
    if (url.origin !== origin) return "/";
    return `${url.pathname}${url.search}${url.hash}`;
  } catch {
    return "/";
  }
}
