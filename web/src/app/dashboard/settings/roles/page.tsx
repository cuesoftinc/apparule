// Account Roles: switch the organiser and model roles on or off.
import type { Metadata } from "next";
import { RolesPane } from "@/components/dashboard/settings/RolesPane";

export const metadata: Metadata = { title: "Account roles — Apparule" };

export default function RolesPage() {
  return <RolesPane />;
}
