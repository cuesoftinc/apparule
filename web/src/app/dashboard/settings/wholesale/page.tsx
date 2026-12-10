// Wholesale settings: what buyers see of a designer's collection.
import type { Metadata } from "next";
import { WholesalePane } from "@/components/dashboard/settings/WholesalePane";

export const metadata: Metadata = { title: "Wholesale settings — Apparule" };

export default function Page() {
  return <WholesalePane />;
}
