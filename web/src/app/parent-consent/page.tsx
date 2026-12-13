// The parent or guardian's approval page behind the emailed link (api.md
// parent consent). Public: the parent has no session. Never indexed. The
// link is /parent-consent#<token>: a browser never sends the fragment, so
// no server log holds the token; the page posts it to the API in a body.
import type { Metadata } from "next";
import { ParentConsentFromLink } from "@/components/parent-consent/ParentConsentView";

export const metadata: Metadata = {
  title: "Approve an account — Apparule",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
};

export default function ParentConsentPage() {
  return <ParentConsentFromLink />;
}
