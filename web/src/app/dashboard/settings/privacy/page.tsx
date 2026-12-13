// B7 sub-screen — Privacy and Consent.
import type { Metadata } from "next";
import { PrivacyPane } from "@/components/dashboard/settings/PrivacyPane";

export const metadata: Metadata = {
  title: "Privacy and consent — Apparule",
};

export default function PrivacyPage() {
  return <PrivacyPane />;
}
