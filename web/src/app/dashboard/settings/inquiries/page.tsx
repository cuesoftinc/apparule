// Wholesale inquiries: the threads between buyers and designers.
import type { Metadata } from "next";
import { InquiriesPane } from "@/components/dashboard/settings/InquiriesPane";

export const metadata: Metadata = { title: "Wholesale inquiries — Apparule" };

export default function Page() {
  return <InquiriesPane />;
}
