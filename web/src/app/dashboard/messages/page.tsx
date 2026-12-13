// DM1 — Messages: the inbox pane lives in the segment layout; this is the
// right pane while no chat is open.
import type { Metadata } from "next";
import { MessagesHome } from "@/components/dashboard/messages/MessagesHome";

export const metadata: Metadata = {
  title: "Messages — Apparule",
};

export default function MessagesPage() {
  return <MessagesHome />;
}
