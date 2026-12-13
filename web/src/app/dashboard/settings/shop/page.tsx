// Connect a Cueprise Store (R33).
import type { Metadata } from "next";
import { ShopConnectPane } from "@/components/dashboard/settings/ShopConnectPane";

export const metadata: Metadata = { title: "Cueprise Store — Apparule" };

export default function ShopConnectPage() {
  return <ShopConnectPane />;
}
