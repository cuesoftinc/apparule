// Dashboard segment layout — every Part B screen renders inside the shell
// (NavRail + auth guard + the page's single <main>), behind the age gate.
import { AgeGate } from "@/components/auth/AgeGate";
import { DashboardShell } from "@/components/dashboard/DashboardShell";

export default function DashboardLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <AgeGate>
      <DashboardShell>{children}</DashboardShell>
    </AgeGate>
  );
}
