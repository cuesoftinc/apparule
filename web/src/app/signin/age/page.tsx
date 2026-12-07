import type { Metadata } from "next";
import { AuthFrame } from "@/components/auth/AuthFrame";
import { AgeStep } from "@/components/auth/AgeStep";
import { pageMetadata } from "@/data/seo";

// The age step of a first sign-in, in the signed-out frame (the photograph
// beside or above the form on tablet and desktop, the phone column under 744).
export function generateMetadata(): Metadata {
  return {
    ...pageMetadata(
      "/signin/age",
      "How Old Are You? — Apparule",
      "Tell Apparule your age band to finish signing in",
    ),
    robots: { index: false, follow: false },
  };
}

export default function AgePage() {
  return (
    <AuthFrame>
      <AgeStep />
    </AuthFrame>
  );
}
