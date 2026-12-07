// LV9 and LV10 · /dashboard/fashion-weeks (pages.md D-7 `/app/fashion-weeks`).
import type { Metadata } from "next";
import { FashionWeeksScreen } from "@/components/live/FashionWeeksScreen";

export const metadata: Metadata = { title: "Fashion Weeks — Apparule" };

export default function FashionWeeksPage() {
  return <FashionWeeksScreen />;
}
