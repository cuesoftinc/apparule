// /dashboard/press/replays: early access replays for verified press.
import type { Metadata } from "next";
import { ReplaysScreen } from "@/components/trade/ReplaysScreen";

export const metadata: Metadata = { title: "Early Access Replays — Apparule" };

export default function Page() {
  return <ReplaysScreen />;
}
