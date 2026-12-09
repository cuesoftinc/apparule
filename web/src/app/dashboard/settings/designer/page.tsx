// B8 — Become a Designer.
import type { Metadata } from "next";
import { BecomeDesignerPane } from "@/components/dashboard/settings/BecomeDesignerPane";

export const metadata: Metadata = {
  title: "Become a designer — Apparule",
};

export default function BecomeDesignerPage() {
  return <BecomeDesignerPane />;
}
