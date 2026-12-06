"use client";

// B8 entry: a new account fills Become a Designer, a designer fixes the
// Payout Account (the KYC-lapse banner and payout chip link here).
import { useAuth } from "@/auth/AuthContext";
import { BecomeDesignerPane } from "./BecomeDesignerPane";
import { PayoutAccountPane } from "./PayoutAccountPane";

export function OnboardingPane() {
  const { account } = useAuth();
  return account?.designer.enabled ? (
    <PayoutAccountPane />
  ) : (
    <BecomeDesignerPane />
  );
}
