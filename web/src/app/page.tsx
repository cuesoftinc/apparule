// Public home page `/`: apparule.com, Figma file A, page Landing ·
// apparule.com (Desktop, Phone, Reduced Motion and the fashion weeks
// frames, Light and Dark). Fixed content, no network call; the fashion weeks
// section reads the events data file.
import type { Metadata } from "next";
import { LandingPage } from "@/components/landing/LandingPage";
import { todayIso } from "@/data/fashion-events";
import { PageViewTracker } from "@/components/home/PageViewTracker";

const TITLE = "Apparule — Where Nigerian Fashion Walks";
const DESCRIPTION =
  "Follow designers, like their looks and watch their runway walks, then try any look on your own 3D body before you order.";

export const metadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  openGraph: {
    title: TITLE,
    description: DESCRIPTION,
    url: "https://apparule.com",
    siteName: "Apparule",
    type: "website",
  },
  twitter: {
    card: "summary_large_image",
    title: TITLE,
    description: DESCRIPTION,
  },
};

// Regenerated at most hourly; the fashion weeks dates are set at each regeneration.
export const revalidate = 3600;

export default function HomePage() {
  return (
    <>
      <PageViewTracker path="/" />
      <LandingPage today={todayIso()} />
    </>
  );
}
