// B7 sub-screen — Parent Approval (a 13 to 17 account).
import type { Metadata } from "next";
import { ParentApprovalPane } from "@/components/dashboard/settings/ParentApprovalPane";

export const metadata: Metadata = {
  title: "Parent approval — Apparule",
};

export default function ParentApprovalPage() {
  return <ParentApprovalPane />;
}
