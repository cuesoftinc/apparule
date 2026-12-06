"use client";

// Settings frame (Figma Web 09): the list on the left and the chosen pane on
// the right at 880 px and wider; below that one column, the list at the
// index and the pane alone on its own route.
import type { ReactNode } from "react";
import { usePathname } from "next/navigation";
import clsx from "clsx";
import { SettingsList } from "./SettingsList";
import { SettingsProvider } from "./settings-context";
import { isSettingsIndex, paneForPath } from "./settings-nav";

export function SettingsFrame({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const index = isSettingsIndex(pathname);
  const active = paneForPath(pathname);

  return (
    <SettingsProvider>
      {index ? <h1 className="sr-only min-[880px]:hidden">Settings</h1> : null}
      <div
        data-testid="settings-frame"
        className="mx-auto flex min-h-screen w-full max-w-[1200px] pb-28 min-[880px]:pb-0"
      >
        <div
          className={clsx(
            "w-full shrink-0 min-[880px]:block min-[880px]:w-[392px] min-[880px]:border-r min-[880px]:border-border",
            index ? "block" : "hidden",
          )}
        >
          <div className="min-[880px]:sticky min-[880px]:top-0 min-[880px]:max-h-screen min-[880px]:overflow-y-auto">
            <SettingsList active={active} showBack />
          </div>
        </div>
        <div
          className={clsx(
            "min-w-0 flex-1 min-[880px]:flex",
            index ? "hidden" : "flex",
          )}
        >
          {children}
        </div>
      </div>
    </SettingsProvider>
  );
}
