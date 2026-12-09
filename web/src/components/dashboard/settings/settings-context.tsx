"use client";

// One account read for the whole Settings frame: the list and every pane
// share it, so a saved change shows in both at once. The signed-in copy the
// rail and the profile links read is kept in step both ways.
import { createContext, useContext, useEffect, type ReactNode } from "react";
import { useAuth } from "@/auth/AuthContext";
import { useSettings } from "@/controllers/use-settings";

type SettingsData = ReturnType<typeof useSettings>;

const SettingsContext = createContext<SettingsData | null>(null);

export function SettingsProvider({ children }: { children: ReactNode }) {
  const auth = useAuth();
  const value = useSettings(auth.replaceAccount);
  const { adopt } = value;

  useEffect(() => {
    if (auth.account) adopt(auth.account);
  }, [auth.account, adopt]);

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
