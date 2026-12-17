// Dashboard segment layout — every Part B screen renders inside the shell
// (NavRail + auth guard + the page's single <main>).
import type { Metadata } from "next";
import { DashboardShell } from "@/components/dashboard/DashboardShell";

// The signed-in app is never a search result (src/lib/seo-routes.json: private).
export const metadata: Metadata = { robots: { index: false, follow: false } };

export default function DashboardLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return <DashboardShell>{children}</DashboardShell>;
}
