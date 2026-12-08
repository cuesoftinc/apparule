// /delete-account: the public account-deletion page the store listings link
// to. Crawlable, no sign-in; the steps lead to the signed-in delete screen.
import type { Metadata } from "next";
import { DeleteAccountPage } from "@/components/landing/DeleteAccountPage";
import { DELETE_PAGE } from "@/components/landing/public-pages-content";
import { pageMetadata } from "@/data/seo";
import { DELETE_ACCOUNT_PATH } from "@/lib/support";

export function generateMetadata(): Metadata {
  return pageMetadata(
    DELETE_ACCOUNT_PATH,
    DELETE_PAGE.title,
    DELETE_PAGE.description,
  );
}

export default function Page() {
  return <DeleteAccountPage />;
}
