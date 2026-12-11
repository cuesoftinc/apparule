// /privacy: what Apparule collects, who sees a snapshot, the 30-day photo
// retention and the rights links. Crawlable, no sign-in; the full notice is
// linked from it.
import type { Metadata } from "next";
import { PrivacyPage } from "@/components/landing/PrivacyPage";
import { PRIVACY_PAGE } from "@/components/landing/public-pages-content";
import {
  localizedPageMetadata,
  type PageSearchParams,
} from "@/data/localized-seo";
import { PRIVACY_PATH } from "@/lib/support";

export function generateMetadata({
  searchParams,
}: {
  searchParams: PageSearchParams;
}): Promise<Metadata> {
  return localizedPageMetadata(
    PRIVACY_PATH,
    PRIVACY_PAGE.title,
    PRIVACY_PAGE.description,
    searchParams,
  );
}

export default function Page() {
  return <PrivacyPage />;
}
