// B7 sub-screen — Appearance.
import type { Metadata } from "next";
import { AppearancePane } from "@/components/dashboard/settings/AppearancePane";

export const metadata: Metadata = {
  title: "Appearance — Apparule",
};

export default function AppearancePage() {
  return <AppearancePane />;
}
