import { siteHost } from "@/lib/site";

/**
 * The browser-facing hostname, which is not what `Host` carries here.
 *
 * Behind Cloudflare and App Hosting the container sees an internal `Host` and
 * the real name arrives in `x-forwarded-host`, so that header is read first.
 */
export function publicHost(received: {
  get(name: string): string | null;
}): string {
  for (const name of ["x-forwarded-host", "host"]) {
    const first = (received.get(name) ?? "").split(",")[0].trim();
    if (first) return first.toLowerCase().replace(/:(443|80)$/, "");
  }
  return "";
}

/**
 * Whether a request came in on a host that is not this deployment's own public
 * one (staging, a preview, localhost): such a host is never indexed. Fails OPEN
 * on an unresolvable host: wrongly crawling staging costs a little crawl
 * budget, wrongly refusing production removes the site from the index.
 */
export function isForeignHost(received: {
  get(name: string): string | null;
}): boolean {
  const host = publicHost(received);
  return host !== "" && host !== siteHost();
}
