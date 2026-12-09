// /support: the one support destination of the web, the apps and both store
// listings. Crawlable, no sign-in.
import type { Metadata } from "next";
import { SupportPage } from "@/components/landing/SupportPage";
import { SUPPORT_PAGE } from "@/components/landing/public-pages-content";
import { pageMetadata } from "@/data/seo";
import { SUPPORT_PATH } from "@/lib/support";

export function generateMetadata(): Metadata {
  return pageMetadata(
    SUPPORT_PATH,
    SUPPORT_PAGE.title,
    SUPPORT_PAGE.description,
  );
}

export default function Page() {
  return <SupportPage />;
}
