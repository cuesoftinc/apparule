"use client";

// What the Messages screens inside the shared layout need from it: opening New
// Message from the empty pane, and whether the inbox is still loading (the
// right pane then shows the chat skeleton, as the Loading frame does), and a key
// that changes whenever the inbox's rows or state change.
import { createContext, useContext } from "react";

export interface MessagesContextValue {
  openCompose: () => void;
  inboxLoading: boolean;
  listKey: string;
  /** Ids of the order threads in the inbox: they open in the detail pane too. */
  orderIds: ReadonlySet<string>;
}

export const MessagesContext = createContext<MessagesContextValue>({
  openCompose: () => undefined,
  inboxLoading: false,
  listKey: "",
  orderIds: new Set<string>(),
});

export function useMessages(): MessagesContextValue {
  return useContext(MessagesContext);
}
