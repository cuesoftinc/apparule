// B8 — Designer onboarding and KYC: Become a Designer for a new account, the
// Payout Account for a designer, inside the Settings frame.
import type { Metadata } from "next";
import { OnboardingPane } from "@/components/dashboard/settings/OnboardingPane";
import { SettingsFrame } from "@/components/dashboard/settings/SettingsFrame";

export const metadata: Metadata = {
  title: "Designer onboarding — Apparule",
};

export default function DesignerOnboardingPage() {
  return (
    <SettingsFrame>
      <OnboardingPane />
    </SettingsFrame>
  );
}
