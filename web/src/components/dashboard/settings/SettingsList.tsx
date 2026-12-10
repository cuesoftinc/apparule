"use client";

// The Settings list (Figma Web 09): Account, App and Designers rows with the
// pane each opens highlighted, the Height Unit switch and Log Out.
import { Pressable } from "@/components/ui/Pressable";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { ArrowLeft, ShieldCheck } from "lucide-react";
import { useAuth } from "@/auth/AuthContext";
import { payoutsAvailable } from "@/models";
import { useUnits } from "@/controllers/use-units";
import type { UnitSystem } from "@/lib/height";
import { useTheme } from "@/design/ThemeProvider";
import { useT } from "@/i18n/I18nProvider";
import { Banner } from "@/components/ui/Banner";
import {
  PARENT_APPROVAL,
  parentConsentLabel,
  waitingForParent,
} from "@/components/parent-consent/parent-consent-copy";
import { PaneHeader } from "./PaneParts";
import { SectionHead, SettingsRow } from "./SettingsRow";
import {
  ACCOUNT_SECTION,
  APPEARANCE_ITEM,
  DESIGNER_SECTION,
  HEIGHT_ICON,
  HELP_ICON,
  PARENT_APPROVAL_HREF,
  SUPPORT_HREF,
  type SettingsNavItem,
  type SettingsPane,
} from "./settings-nav";
import { N_ } from "@/i18n/marker";

const THEME_LABEL = {
  system: N_("System"),
  light: N_("Light"),
  dark: N_("Dark"),
};

function HeightUnitSwitch() {
  const t = useT();
  const { system: unit, setSystem: setUnit } = useUnits();
  const options: { value: UnitSystem; label: string }[] = [
    { value: "imperial", label: N_("ft in") },
    { value: "metric", label: "cm" },
  ];
  return (
    <div
      role="radiogroup"
      aria-label={t("Height Unit")}
      className="flex shrink-0 items-center gap-1"
    >
      {options.map((option) => (
        <Pressable
          key={option.value}
          type="button"
          role="radio"
          aria-checked={unit === option.value}
          onClick={() => setUnit(option.value)}
          className={clsx(
            "h-10 min-w-12 cursor-pointer rounded-pill px-3 text-caption font-semibold",
            "transition-colors duration-120 ease-standard motion-reduce:transition-none",
            unit === option.value
              ? "bg-accent-start/12 text-text"
              : "text-text-2 hover:bg-text/5 active:bg-text/10",
          )}
        >
          {option.label}
        </Pressable>
      ))}
    </div>
  );
}

export function SettingsList({
  active,
  showBack = true,
  header = true,
}: {
  active: SettingsPane | null;
  showBack?: boolean;
  /** Off inside the Settings page, whose page header is the title. */
  header?: boolean;
}) {
  const router = useRouter();
  const auth = useAuth();
  const { preference } = useTheme();
  const parentConsent = auth.account?.parent_consent ?? null;
  const t = useT();
  const row = (item: SettingsNavItem) => (
    <SettingsRow
      key={item.pane}
      icon={item.icon}
      title={t(item.title)}
      subtitle={item.subtitle ? t(item.subtitle) : undefined}
      href={item.href}
      selected={active === item.pane}
      testId={`settings-row-${item.pane}`}
    />
  );
  const goBack = () => {
    const own = auth.account?.username;
    router.push(own ? `/dashboard/${own}` : "/dashboard");
  };

  return (
    <nav aria-label={t("Settings")} className="flex min-w-0 flex-col">
      {header ? (
        <PaneHeader
          title={t("Settings")}
          onBack={showBack ? goBack : undefined}
          backLabel={t("Back to profile")}
        />
      ) : null}
      <div className="flex flex-col pb-6">
        {waitingForParent(parentConsent) ? (
          <div className="px-4 pb-2">
            <Banner tone="warn">
              {t(
                "Your parent or guardian needs to approve your account first.",
              )}
            </Banner>
          </div>
        ) : null}
        <SectionHead>{t(ACCOUNT_SECTION.title)}</SectionHead>
        {parentConsent ? (
          <SettingsRow
            icon={ShieldCheck}
            title={PARENT_APPROVAL}
            value={parentConsentLabel(parentConsent)}
            href={PARENT_APPROVAL_HREF}
            selected={active === "parent"}
            testId="settings-row-parent"
          />
        ) : null}
        {ACCOUNT_SECTION.items.map(row)}
        <SectionHead>{t("settingsAppSection")}</SectionHead>
        <SettingsRow
          icon={APPEARANCE_ITEM.icon}
          title={t(APPEARANCE_ITEM.title)}
          value={t(THEME_LABEL[preference])}
          href={APPEARANCE_ITEM.href}
          selected={active === "appearance"}
          testId="settings-row-appearance"
        />
        <SettingsRow
          icon={HEIGHT_ICON}
          title={t("Height Unit")}
          subtitle={t("Enter and show your height")}
          trailing={<HeightUnitSwitch />}
          chevron={false}
        />
        <SettingsRow
          icon={HELP_ICON}
          title={t("Help and Support")}
          href={SUPPORT_HREF}
          external
        />
        <SectionHead>{t(DESIGNER_SECTION.title)}</SectionHead>
        {payoutsAvailable(auth.account)
          ? DESIGNER_SECTION.items.map(row)
          : DESIGNER_SECTION.items
              .filter((item) => item.pane !== "payout")
              .map((item) =>
                item.pane === "designer" && auth.account?.designer.enabled
                  ? row({
                      ...item,
                      title: N_("Designer profile active"),
                      subtitle: N_("Payouts aren't available on this account"),
                    })
                  : row(item),
              )}
        {/* From 880 the list scrolls inside a viewport-tall column, so on a
            short window Log Out rests at the column's foot, whole and in
            view, while the rows above it scroll. */}
        <div className="min-[880px]:sticky min-[880px]:bottom-0 min-[880px]:bg-bg">
          <SettingsRow
            icon={ArrowLeft}
            title={t("Log Out")}
            chevron={false}
            testId="settings-log-out"
            onClick={() => {
              void auth.signOut().then(() => router.replace("/signin"));
            }}
          />
        </div>
      </div>
    </nav>
  );
}
