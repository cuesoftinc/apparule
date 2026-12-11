import type { MetadataRoute } from "next";
import { absoluteUrl } from "@/lib/site";
import {
  CHILD_SAFETY_PATH,
  DELETE_ACCOUNT_PATH,
  PRIVACY_PATH,
  SUPPORT_PATH,
} from "@/lib/support";

/**
 * Public surface only: the home page, the public Scalar API reference, and
 * the support, account-deletion and child safety pages the store listings link to. Auth (/signin) and app (/dashboard/*) routes stay out by design;
 * /p/* permalinks are runtime content, not build-time marketing routes.
 */
export default function sitemap(): MetadataRoute.Sitemap {
  return [
    { url: absoluteUrl("/"), changeFrequency: "weekly", priority: 1 },
    { url: absoluteUrl("/docs/api"), changeFrequency: "weekly", priority: 0.5 },
    {
      url: absoluteUrl(SUPPORT_PATH),
      changeFrequency: "monthly",
      priority: 0.4,
    },
    {
      url: absoluteUrl(DELETE_ACCOUNT_PATH),
      changeFrequency: "monthly",
      priority: 0.3,
    },
    {
      url: absoluteUrl(PRIVACY_PATH),
      changeFrequency: "monthly",
      priority: 0.3,
    },
    {
      url: absoluteUrl(CHILD_SAFETY_PATH),
      changeFrequency: "monthly",
      priority: 0.3,
    },
  ];
}
