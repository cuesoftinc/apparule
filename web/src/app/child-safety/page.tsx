// /child-safety: the child safety standards the Google Play child safety form
// links to. Crawlable, no sign-in.
import type { Metadata } from "next";
import { ChildSafetyPage } from "@/components/landing/ChildSafetyPage";
import { CHILD_SAFETY_PAGE } from "@/components/landing/public-pages-content";
import {
  localizedPageMetadata,
  type PageSearchParams,
} from "@/data/localized-seo";
import { CHILD_SAFETY_PATH } from "@/lib/support";

export function generateMetadata({
  searchParams,
}: {
  searchParams: PageSearchParams;
}): Promise<Metadata> {
  return localizedPageMetadata(
    CHILD_SAFETY_PATH,
    CHILD_SAFETY_PAGE.title,
    CHILD_SAFETY_PAGE.description,
    searchParams,
  );
}

export default function Page() {
  return <ChildSafetyPage />;
}
