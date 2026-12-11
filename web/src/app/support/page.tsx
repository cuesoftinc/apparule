// /support: the one support destination of the web, the apps and both store
// listings. Crawlable, no sign-in.
import type { Metadata } from "next";
import { SupportPage } from "@/components/landing/SupportPage";
import { SUPPORT_PAGE } from "@/components/landing/public-pages-content";
import {
  localizedPageMetadata,
  type PageSearchParams,
} from "@/data/localized-seo";
import { SUPPORT_PATH } from "@/lib/support";

export function generateMetadata({
  searchParams,
}: {
  searchParams: PageSearchParams;
}): Promise<Metadata> {
  return localizedPageMetadata(
    SUPPORT_PATH,
    SUPPORT_PAGE.title,
    SUPPORT_PAGE.description,
    searchParams,
  );
}

export default function Page() {
  return <SupportPage />;
}
