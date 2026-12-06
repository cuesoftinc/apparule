"use client";

// One account read for the whole Settings frame: the list and every pane
// share it, so a saved change shows in both at once.
import { createContext, useContext, type ReactNode } from "react";
import { useSettings } from "@/controllers/use-settings";

type SettingsData = ReturnType<typeof useSettings>;

const SettingsContext = createContext<SettingsData | null>(null);

export function SettingsProvider({ children }: { children: ReactNode }) {
  const value = useSettings();
  return (
    <SettingsContext.Provider value={value}>
      {children}
    </SettingsContext.Provider>
  );
}

export function useSettingsData(): SettingsData {
  const value = useContext(SettingsContext);
  if (!value) throw new Error("useSettingsData needs a SettingsProvider");
  return value;
}
