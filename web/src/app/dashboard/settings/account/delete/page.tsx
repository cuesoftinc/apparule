// B7 sub-screen — Delete Account.
import type { Metadata } from "next";
import { DeleteAccountPane } from "@/components/dashboard/settings/DeleteAccountPane";

export const metadata: Metadata = {
  title: "Delete account — Apparule",
};

export default function DeleteAccountPage() {
  return <DeleteAccountPane />;
}
