// B7 — Settings (web-implementation.md §4 route map): the index shows Account and Data beside the list.
import type { Metadata } from "next";
import { AccountDataPane } from "@/components/dashboard/settings/AccountDataPane";

export const metadata: Metadata = {
  title: "Settings — Apparule",
};

export default function SettingsPage() {
  return <AccountDataPane />;
}
