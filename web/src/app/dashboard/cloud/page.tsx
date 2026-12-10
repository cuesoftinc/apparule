// Apparule Cloud: ask for a hosted instance and follow its status (APP-002).
import type { Metadata } from "next";
import { CloudRequestView } from "@/components/dashboard/cloud/CloudRequestView";

export const metadata: Metadata = {
  title: "Apparule Cloud — Apparule",
};

export default function CloudPage() {
  return <CloudRequestView />;
}
