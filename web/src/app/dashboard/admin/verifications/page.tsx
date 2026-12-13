// Staff queue of press and buyer verification requests (R122), behind the staff guard.
import type { Metadata } from "next";
import { VerificationsView } from "@/components/dashboard/admin/VerificationsView";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = {
  title: "Verifications — Apparule",
};

export default function VerificationsPage() {
  return (
    <CapabilityGate capability="press_buyers">
      <VerificationsView />
    </CapabilityGate>
  );
}
