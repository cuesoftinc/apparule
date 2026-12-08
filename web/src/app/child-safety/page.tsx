// /child-safety: the child safety standards the Google Play child safety form
// links to. Crawlable, no sign-in.
import type { Metadata } from "next";
import { ChildSafetyPage } from "@/components/landing/ChildSafetyPage";
import { CHILD_SAFETY_PAGE } from "@/components/landing/public-pages-content";
import { pageMetadata } from "@/data/seo";
import { CHILD_SAFETY_PATH } from "@/lib/support";

export function generateMetadata(): Metadata {
  return pageMetadata(
    CHILD_SAFETY_PATH,
    CHILD_SAFETY_PAGE.title,
    CHILD_SAFETY_PAGE.description,
  );
}

export default function Page() {
  return <ChildSafetyPage />;
}
