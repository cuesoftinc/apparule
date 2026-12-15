// The shop customer's page behind the link that asks for their consent: who
// asks, what for and which measurements, with Agree and Decline, and Withdraw
// once agreed. Public, with no account, and never indexed. The link is
// /client-consent#<token>: a browser never sends the fragment, so no server
// log holds the token; the page posts it to the API in a body.
import type { Metadata } from "next";
import { ClientConsentFromLink } from "@/components/client-consent/ClientConsentView";

export const metadata: Metadata = {
  title: "Your consent — Apparule",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
};

export default function ClientConsentPage() {
  return <ClientConsentFromLink />;
}
