// B9 — Earnings (web-implementation.md §4 route map), inside the Settings frame.
import type { Metadata } from "next";
import { EarningsPane } from "@/components/dashboard/settings/EarningsPane";
import { SettingsFrame } from "@/components/dashboard/settings/SettingsFrame";

export const metadata: Metadata = {
  title: "Earnings — Apparule",
};

export default function EarningsPage() {
  return (
    <SettingsFrame>
      <EarningsPane />
    </SettingsFrame>
  );
}
