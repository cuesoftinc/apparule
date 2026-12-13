"use client";

// What the shell lends to screens that draw their own phone header: the
// Create chooser opener and the unread-notifications flag.
import { createContext, useContext } from "react";

export interface ShellChrome {
  /** Opens the Create menu beside the control that was pressed. */
  openCreate: (anchor?: HTMLElement | null) => void;
  unread: boolean;
  messagesUnread: boolean;
}

const ShellChromeContext = createContext<ShellChrome>({
  openCreate: () => undefined,
  unread: false,
  messagesUnread: false,
});

export const ShellChromeProvider = ShellChromeContext.Provider;

export function useShellChrome(): ShellChrome {
  return useContext(ShellChromeContext);
}
