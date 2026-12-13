"use client";

// Settings frame (Figma Web 09) on the desktop page scaffold: from 744 the
// page title "Settings" sits left with no back arrow (the rail opens it);
// from 880 the list column sits beside the chosen pane and both scroll
// inside the viewport-tall page. Under 880 one column: the list at the index
// and each pane alone on its own route, with its arrow back to the list.
// While the account loads or fails at the index, the list's place (under
// 880) or the pane's place (from 880) shows the skeleton or the error.
import type { ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import clsx from "clsx";
import { useAuth } from "@/auth/AuthContext";
import {
  AppPage,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { useT } from "@/i18n/I18nProvider";
import { RowsSkeleton } from "./PaneParts";
import { SettingsList } from "./SettingsList";
import { SettingsProvider, useSettingsData } from "./settings-context";
import { isSettingsIndex, paneForPath } from "./settings-nav";
import { N_ } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

/** The Settings list's sections: Account 9 rows, App 3, Designers 7 and Log Out. */
const LIST_SECTIONS = [9, 3, 8];
/** Account and Data, the pane the index shows: Your Data 3, Delete 1. */
const ACCOUNT_SECTIONS = [3, 1];

function PlaceholderState({ sections }: { sections: number[] }) {
  const t = useT();
  const settings = useSettingsData();
  return settings.loading ? (
    <RowsSkeleton sections={sections} />
  ) : (
    <ErrorState
      fill
      title={t("Couldn't load settings")}
      onRetry={() => void settings.reload()}
    />
  );
}

function FrameBody({ children }: { children: ReactNode }) {
  const t = useT();
  const pathname = usePathname();
  const router = useRouter();
  const { account } = useAuth();
  const settings = useSettingsData();
  const index = isSettingsIndex(pathname);
  const active = paneForPath(pathname, useAuth().account?.designer.enabled);
  const placeholder = index && (settings.loading || Boolean(settings.error));
  const toProfile = () =>
    router.push(account ? `/dashboard/${account.username}` : "/dashboard");

  return (
    // Under 744 the frame keeps the phone's full-screen height, so a pane's
    // footer still sits at the foot above the tab bar.
    <AppPage fill className="max-md:min-h-screen">
      {/* On a pane's own route under 880 the pane is the page. */}
      <div
        className={clsx(
          "flex shrink-0 flex-col",
          !index && "hidden min-[880px]:flex",
        )}
      >
        <PageHeader
          title={t("Settings")}
          back={{
            hideFrom: "md",
            label: N_("Back to profile"),
            onBack: toProfile,
          }}
        />
      </div>
      {placeholder && !settings.loading ? (
        // The error takes the list's place under 880, centred in the space
        // (on a phone: in the space above the tab bar's clearance, as before).
        <PageState className="max-md:py-0 max-md:pb-28 min-[880px]:hidden">
          <ErrorState
            fill
            title={t("Couldn't load settings")}
            onRetry={() => void settings.reload()}
          />
        </PageState>
      ) : null}
      <div
        data-testid="settings-frame"
        className={clsx(
          "flex min-h-0 w-full flex-1 pb-28 md:pb-0 min-[880px]:mt-6 min-[880px]:gap-8",
          placeholder && !settings.loading && "max-[879px]:hidden",
        )}
      >
        <div
          data-testid="settings-list-pane"
          className={clsx(
            // The rows' own 16 px inset bleeds past the content edge, so
            // their icons line up with the page title.
            "w-full shrink-0 md:-mx-4 md:mt-2 md:w-[calc(100%+2rem)] min-[880px]:mx-0 min-[880px]:-ms-4 min-[880px]:mt-0 min-[880px]:flex min-[880px]:w-[320px] min-[880px]:flex-col lg:w-[360px] xl:w-[400px]",
            index ? "block" : "hidden",
          )}
        >
          {placeholder ? (
            <div
              className="min-[880px]:hidden"
              data-testid="settings-placeholder"
            >
              <PlaceholderState sections={LIST_SECTIONS} />
            </div>
          ) : null}
          <div
            className={clsx(
              "min-[880px]:flex min-[880px]:min-h-0 min-[880px]:flex-1 min-[880px]:flex-col",
              placeholder && "max-[879px]:hidden",
            )}
          >
            <SettingsList active={active} header={false} />
          </div>
        </div>
        <div
          data-testid="settings-pane-slot"
          className={clsx(
            "min-w-0 flex-1 md:-mx-4 min-[880px]:ms-0 min-[880px]:-me-4 min-[880px]:overflow-y-auto",
            index ? "hidden min-[880px]:flex" : "flex",
          )}
        >
          {placeholder ? (
            // the index's pane, Account and Data, titled while it loads
            <section
              aria-label={t("Account and Data")}
              data-testid="settings-placeholder-pane"
              className="flex min-w-0 flex-1 flex-col"
            >
              <PageHeader
                title={t("Account and Data")}
                back={{ hideFrom: "split" }}
                headingLevel={2}
              />
              <PlaceholderState sections={ACCOUNT_SECTIONS} />
            </section>
          ) : (
            children
          )}
        </div>
      </div>
    </AppPage>
  );
}

export function SettingsFrame({ children }: { children: ReactNode }) {
  return (
    <SettingsProvider>
      <FrameBody>{children}</FrameBody>
    </SettingsProvider>
  );
}
