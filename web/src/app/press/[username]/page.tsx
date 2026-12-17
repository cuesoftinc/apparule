// /press/{username}: an outlet's public press profile (R122), linked from the
// Verified Press badge by a name.
import type { Metadata } from "next";
import { PressProfileScreen } from "@/components/trade/PressProfileScreen";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = {
  title: "Press Profile — Apparule",
  robots: { index: false, follow: false },
};

export default async function PressProfilePage({
  params,
}: {
  params: Promise<{ username: string }>;
}) {
  const { username } = await params;
  return (
    <CapabilityGate capability="press_buyers">
      <PressProfileScreen username={decodeURIComponent(username)} />
    </CapabilityGate>
  );
}
