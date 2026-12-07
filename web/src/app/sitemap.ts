import type { MetadataRoute } from "next";
import { absoluteUrl } from "@/lib/site";

/**
 * Public marketing surface only: the home page and the public Scalar API
 * reference. Auth (/signin) and app (/dashboard/*) routes stay out by design;
 * /p/* permalinks are runtime content, not build-time marketing routes.
 */
export default function sitemap(): MetadataRoute.Sitemap {
  return [
    { url: absoluteUrl("/"), changeFrequency: "weekly", priority: 1 },
    { url: absoluteUrl("/docs/api"), changeFrequency: "weekly", priority: 0.5 },
  ];
}
