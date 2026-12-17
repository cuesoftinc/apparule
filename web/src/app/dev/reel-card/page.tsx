import { notFound } from "next/navigation";
import { env } from "@/config/env";
import { ReelCardPreview } from "./preview";

// Dev-only: the feed Reel Card in its states for the visual QA loop.
export const metadata = {
  title: "Reel Card — Apparule dev",
  robots: { index: false, follow: false },
};

export default function DevReelCardPage() {
  if (process.env.NODE_ENV === "production" && !env.testMode) {
    notFound();
  }
  return <ReelCardPreview />;
}
