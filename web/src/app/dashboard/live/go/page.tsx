// LV3 · /dashboard/live/go: Go Live · Setup.
import type { Metadata } from "next";
import { GoLiveScreen } from "@/components/live/GoLiveScreen";

export const metadata: Metadata = { title: "Go Live — Apparule" };

export default function GoLivePage() {
  return <GoLiveScreen />;
}
