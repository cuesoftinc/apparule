// B7 sub-screen — Body: the body the 3D models show.
import type { Metadata } from "next";
import { BodyPane } from "@/components/dashboard/settings/BodyPane";

export const metadata: Metadata = {
  title: "Body — Apparule",
};

export default function BodyPage() {
  return <BodyPane />;
}
