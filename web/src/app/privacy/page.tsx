// /privacy: what Apparule collects, who sees a snapshot, the 30-day photo
// retention and the rights links. Crawlable, no sign-in; the full notice is
// linked from it.
import type { Metadata } from "next";
import { PrivacyPage } from "@/components/landing/PrivacyPage";
import { PRIVACY_PAGE } from "@/components/landing/public-pages-content";
import { pageMetadata } from "@/data/seo";
import { PRIVACY_PATH } from "@/lib/support";

export function generateMetadata(): Metadata {
  return pageMetadata(
    PRIVACY_PATH,
    PRIVACY_PAGE.title,
    PRIVACY_PAGE.description,
  );
}

export default function Page() {
  return <PrivacyPage />;
}
