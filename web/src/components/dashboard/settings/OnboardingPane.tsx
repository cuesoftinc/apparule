"use client";

// B8 entry: a new account fills Become a Designer, a designer fixes the
// Payout Account (the KYC-lapse banner and payout chip link here). The
// choice is made when the page opens, so Application sent stays on screen
// after the account turns into a designer.
import { useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { BecomeDesignerPane } from "./BecomeDesignerPane";
import { PayoutAccountPane } from "./PayoutAccountPane";

export function OnboardingPane() {
  const { account } = useAuth();
  const [designerOnOpen] = useState(account?.designer.enabled ?? false);
  return designerOnOpen ? <PayoutAccountPane /> : <BecomeDesignerPane />;
}
