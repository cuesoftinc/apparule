import type { MetadataRoute } from "next";
import { headers } from "next/headers";
import { absoluteUrl, isSiteLive, siteHost } from "@/lib/site";

/**
 * The browser-facing hostname, which is not what `Host` carries here.
 *
 * Behind Cloudflare and App Hosting the container sees an internal `Host` and
 * the real name arrives in `x-forwarded-host`, so that header is read first.
 * Reading only `Host` would serve Disallow to every crawler on the live site.
 */
function publicHost(received: Headers): string {
  for (const name of ["x-forwarded-host", "host"]) {
    const first = (received.get(name) ?? "").split(",")[0].trim();
    if (first) return first.toLowerCase().replace(/:(443|80)$/, "");
  }
  return "";
}

const REFUSE_ALL: MetadataRoute.Robots = {
  rules: { userAgent: "*", disallow: "/" },
};

/**
 * Crawl policy, decided by the edition and by the host that asked: the public
 * marketing surface is crawlable on the live host, the authed app shell and
 * API routes are fenced off, and a deployment that is not live (apparule.com
 * before launch), staging and previews refuse every crawler.
 *
 * Fails OPEN on an unresolvable host: wrongly crawling staging costs a little
 * crawl budget, wrongly refusing production removes the site from the index.
 */
export default async function robots(): Promise<MetadataRoute.Robots> {
  if (!isSiteLive()) return REFUSE_ALL;

  const host = publicHost(await headers());
  if (host && host !== siteHost()) return REFUSE_ALL;

  return {
    rules: [{ userAgent: "*", allow: "/", disallow: ["/dashboard", "/api"] }],
    sitemap: absoluteUrl("/sitemap.xml"),
  };
}
