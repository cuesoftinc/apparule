// Settings sub-screen — Measurement Sharing (R5).
import type { Metadata } from "next";
import { MeasurementSharingPane } from "@/components/dashboard/settings/MeasurementSharingPane";

export const metadata: Metadata = {
  title: "Measurement sharing — Apparule",
};

export default function MeasurementSharingPage() {
  return <MeasurementSharingPane />;
}
