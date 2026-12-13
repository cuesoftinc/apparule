// /press/{username}: an outlet's press page, inside the signed-in shell.
import { DashboardShell } from "@/components/dashboard/DashboardShell";

export default function PressLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return <DashboardShell>{children}</DashboardShell>;
}
