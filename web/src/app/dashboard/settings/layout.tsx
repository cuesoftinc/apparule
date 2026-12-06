// Settings segment layout: the list beside every pane (Figma Web 09).
import { SettingsFrame } from "@/components/dashboard/settings/SettingsFrame";

export default function SettingsLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return <SettingsFrame>{children}</SettingsFrame>;
}
