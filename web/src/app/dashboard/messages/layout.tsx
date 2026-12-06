// Messages segment layout — the inbox pane stays mounted while the open chat
// changes (web-implementation.md §4 route map, pages.md D-7).
import { MessagesLayout } from "@/components/dashboard/messages/MessagesLayout";

export default function MessagesSegmentLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return <MessagesLayout>{children}</MessagesLayout>;
}
