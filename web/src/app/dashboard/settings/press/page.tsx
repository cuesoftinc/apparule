// Press account: outlet, badge, passes and early access.
import type { Metadata } from "next";
import { PressPane } from "@/components/dashboard/settings/PressPane";

export const metadata: Metadata = { title: "Press account — Apparule" };

export default function Page() {
  return <PressPane />;
}
