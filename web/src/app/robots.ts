import type { MetadataRoute } from "next";
import { headers } from "next/headers";
import { isForeignHost } from "@/lib/crawl-host";
import { absoluteUrl } from "@/lib/site";
import routes from "@/lib/seo-routes.json";

const REFUSE_ALL: MetadataRoute.Robots = {
  rules: { userAgent: "*", disallow: "/" },
};

/** The private routes of src/lib/seo-routes.json, as the paths robots.txt fences off. */
export const DISALLOWED = routes.private;

/**
 * Crawl policy, decided by the host that asked: the public marketing and
 * content surface is crawlable on the deployment's own host, the authed app
 * shell, sign-in, API and machine routes are fenced off, and staging and
 * previews refuse every crawler. Both editions follow the same rule.
 */
export default async function robots(): Promise<MetadataRoute.Robots> {
  if (isForeignHost(await headers())) return REFUSE_ALL;

  return {
    rules: [{ userAgent: "*", allow: "/", disallow: DISALLOWED }],
    sitemap: absoluteUrl("/sitemap.xml"),
  };
}
