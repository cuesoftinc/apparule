// Help and Support inside the app: contact lines and the help links, beside the settings list.
import type { Metadata } from "next";
import { HelpPane } from "@/components/dashboard/settings/HelpPane";

export const metadata: Metadata = { title: "Help and support — Apparule" };

export default function HelpPage() {
  return <HelpPane />;
}
