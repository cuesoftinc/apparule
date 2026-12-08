"use client";

// Settings frame (Figma Web 09): the list on the left and the chosen pane on
// the right at 880 px and wider; below that one column, the list at the
// index and the pane alone on its own route. While the account loads or
// fails at the index, a Settings placeholder takes the pane's place (the
// whole screen on a phone).
import type { ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import clsx from "clsx";
import { useAuth } from "@/auth/AuthContext";
import { ListSkeleton, PaneError, PaneHeader } from "./PaneParts";
import { SettingsList } from "./SettingsList";
import { SettingsProvider, useSettingsData } from "./settings-context";
import { isSettingsIndex, paneForPath } from "./settings-nav";

function SettingsPlaceholder() {
  const router = useRouter();
  const { account } = useAuth();
  const settings = useSettingsData();
  return (
    <section
      aria-label="Settings"
      data-testid="settings-placeholder"
      className="flex min-w-0 flex-1 flex-col"
    >
      <PaneHeader
        title="Settings"
        headingLevel={2}
        backLabel="Back to profile"
        onBack={() =>
          router.push(account ? `/dashboard/${account.username}` : "/dashboard")
        }
      />
      {settings.loading ? (
        <ListSkeleton />
      ) : (
        <PaneError
          title="Couldn't load settings"
          onRetry={() => void settings.reload()}
        />
      )}
    </section>
  );
}

function FrameBody({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const settings = useSettingsData();
  const index = isSettingsIndex(pathname);
  const active = paneForPath(pathname, useAuth().account?.designer.enabled);
  const placeholder = index && (settings.loading || Boolean(settings.error));

  return (
    <>
      {index ? <h1 className="sr-only min-[880px]:hidden">Settings</h1> : null}
      <div
        data-testid="settings-frame"
        className="mx-auto flex min-h-screen w-full max-w-[1200px] pb-28 min-[880px]:pb-0"
      >
        {placeholder ? (
          <div className="flex min-w-0 flex-1 min-[880px]:hidden">
            <SettingsPlaceholder />
          </div>
        ) : null}
        <div
          className={clsx(
            "w-full shrink-0 min-[880px]:block min-[880px]:w-[388px] min-[1264px]:w-[400px] min-[880px]:border-r min-[880px]:border-border",
            index && !placeholder ? "block" : "hidden",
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
          {placeholder ? <SettingsPlaceholder /> : children}
        </div>
      </div>
    </>
  );
}

export function SettingsFrame({ children }: { children: ReactNode }) {
  return (
    <SettingsProvider>
      <FrameBody>{children}</FrameBody>
    </SettingsProvider>
  );
}
