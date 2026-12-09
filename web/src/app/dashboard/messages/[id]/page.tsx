// DM3 — a conversation: the chat pane (or an order thread), with Group Info beside it.
import type { Metadata } from "next";
import { ConversationPane } from "@/components/dashboard/messages/ConversationPane";

export const metadata: Metadata = {
  title: "Messages — Apparule",
};

export default async function ConversationPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <ConversationPane key={id} id={id} />;
}
