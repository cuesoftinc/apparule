// The parent or guardian's approval page behind the emailed link (api.md
// parent consent). Public: the parent has no session. Never indexed.
import type { Metadata } from "next";
import { ParentConsentView } from "@/components/parent-consent/ParentConsentView";

export const metadata: Metadata = {
  title: "Approve an account — Apparule",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
};

export default async function ParentConsentPage({
  params,
}: {
  params: Promise<{ token: string }>;
}) {
  const { token } = await params;
  return <ParentConsentView token={token} />;
}
