// B7 sub-screen — Account and Data.
import type { Metadata } from "next";
import { AccountDataPane } from "@/components/dashboard/settings/AccountDataPane";

export const metadata: Metadata = {
  title: "Account and data — Apparule",
};

export default function AccountDataPage() {
  return <AccountDataPane />;
}
