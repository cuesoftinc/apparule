"use client";

// The open conversation of the Messages frame: a chat, or an order thread
// (an order row of the inbox opens its thread in the detail pane, with the
// order summary pinned and View Order in the menu).
import { OrderThreadPane } from "@/components/dashboard/orders/OrderThreadPane";
import { ChatPane } from "./ChatPane";
import { ChatSkeleton } from "./ChatStates";
import { useMessages } from "./messages-context";

export function ConversationPane({ id }: { id: string }) {
  const { orderIds, inboxLoading } = useMessages();
  if (orderIds.has(id)) return <OrderThreadPane orderId={id} embedded />;
  // the inbox has not said yet whether this id is an order thread
  if (inboxLoading) return <ChatSkeleton />;
  return <ChatPane key={id} id={id} />;
}
