// DM3 — a conversation: the chat pane, with Group Info beside it.
import type { Metadata } from "next";
import { ChatPane } from "@/components/dashboard/messages/ChatPane";

export const metadata: Metadata = {
  title: "Messages — Apparule",
};

export default async function ConversationPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <ChatPane key={id} id={id} />;
}
