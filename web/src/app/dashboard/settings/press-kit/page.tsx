// Press kit: biography, contacts and approved pictures.
import type { Metadata } from "next";
import { PressKitPane } from "@/components/dashboard/settings/PressKitPane";

export const metadata: Metadata = { title: "Press Kit — Apparule" };

export default function Page() {
  return <PressKitPane />;
}
