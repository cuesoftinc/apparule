// /dashboard/studio — the Designer Studio, a page of the You tab (R15).
import type { Metadata } from "next";
import { StudioView } from "@/components/dashboard/studio/StudioView";

export const metadata: Metadata = {
  title: "Designer Studio — Apparule",
};

export default function StudioPage() {
  return <StudioView />;
}
