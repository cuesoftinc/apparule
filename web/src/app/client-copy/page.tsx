// The client's page behind the link of their emailed or texted copy: their
// measurements, with no account. Public and never indexed. The link is
// /client-copy#<token>: a browser never sends the fragment, so no server log
// holds the token; the page posts it to the API in a body.
import type { Metadata } from "next";
import { ClientCopyFromLink } from "@/components/client-copy/ClientCopyView";

export const metadata: Metadata = {
  title: "Your measurements — Apparule",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
};

export default function ClientCopyPage() {
  return <ClientCopyFromLink />;
}
