import type { Metadata } from "next";

// The sign-in handoff is never a search result (src/lib/seo-routes.json: private).
export const metadata: Metadata = { robots: { index: false, follow: false } };

export default function CallbackLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return children;
}
