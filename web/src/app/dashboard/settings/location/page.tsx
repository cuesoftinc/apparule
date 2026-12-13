// B7 sub-screen — Profile Location.
import type { Metadata } from "next";
import { LocationPane } from "@/components/dashboard/settings/LocationPane";

export const metadata: Metadata = {
  title: "Profile location — Apparule",
};

export default function LocationPage() {
  return <LocationPane />;
}
