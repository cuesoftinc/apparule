"use client";

// The Settings list (Figma Web 09): Account, App and Designers rows with the
// pane each opens highlighted, the Height Unit switch and Log Out.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { UnitSwitch } from "@/components/ui/UnitSwitch";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { ConfirmDialog } from "@/components/ui/ConfirmDialog";
import { ArrowLeft, ShieldCheck } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { useCapability } from "@/controllers/use-capabilities";
import { payoutsAvailable } from "@/models";
import { bodyChoiceOf } from "@/models/entities/account";
import { useUnits } from "@/controllers/use-units";
import { useTheme } from "@/design/ThemeProvider";
import { useT } from "@/i18n/I18nProvider";
import { Banner } from "@/components/ui/Banner";
import {
  PARENT_APPROVAL,
  parentConsentLabel,
  waitingForParent,
} from "@/components/parent-consent/parent-consent-copy";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import {
  ACCOUNT_SECTION,
  APPEARANCE_ITEM,
  BODY_ITEM,
  DESIGNER_SECTION,
  HEIGHT_ICON,
  HELP_ICON,
  PARENT_APPROVAL_HREF,
  PRESS_BUYER_PANES,
  HELP_HREF,
  type SettingsNavItem,
  type SettingsPane,
} from "./settings-nav";
import { N_ } from "@/i18n/marker";

const BODY_LABEL = {
  women: N_("Woman"),
  men: N_("Man"),
  neutral: N_("Unisex"),
} as const;

const THEME_LABEL = {
  system: N_("System"),
  light: N_("Light"),
  dark: N_("Dark"),
};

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
  const { system: unit, setSystem: setUnit } = useUnits();
  const parentConsent = auth.account?.parent_consent ?? null;
  const pressBuyers = useCapability("press_buyers");
  const t = useT();
  const [confirmingLogOut, setConfirmingLogOut] = useState(false);
  // A designer sees Designer Profile where a shopper sees Become a Designer.
  const row = (listed: SettingsNavItem) => {
    const item =
      listed.pane === "designer" &&
      auth.account?.designer.enabled &&
      payoutsAvailable(auth.account)
        ? {
            ...listed,
            title: N_("Designer Profile"),
            subtitle: N_("Your brand details and payouts"),
          }
        : listed;
    return (
      <SettingsRow
        key={item.pane}
        icon={item.icon}
        title={t(item.title)}
        subtitle={item.subtitle ? t(item.subtitle) : undefined}
        wrapSubtitle
        href={item.href}
        selected={active === item.pane}
        testId={`settings-row-${item.pane}`}
      />
    );
  };
  const designerItems = DESIGNER_SECTION.items.filter(
    (item) => pressBuyers || !PRESS_BUYER_PANES.includes(item.pane),
  );
  const goBack = () => {
    const own = auth.account?.username;
    router.push(own ? `/dashboard/${own}` : "/dashboard");
  };

  return (
    <nav
      aria-label={t("Settings")}
      className="flex min-w-0 flex-col min-[880px]:min-h-0 min-[880px]:flex-1"
    >
      {header ? (
        <PageHeader
          title={t("Settings")}
          back={{
            label: t("Back to profile"),
            onBack: showBack ? goBack : undefined,
          }}
          headingLevel={2}
        />
      ) : null}
      <div className="flex flex-col min-[880px]:min-h-0 min-[880px]:flex-1 min-[880px]:overflow-y-auto min-[880px]:pb-2">
        {waitingForParent(parentConsent) ? (
          <div className="px-page pb-2">
            <Banner tone="warn">
              {t(
                "Your parent or guardian needs to approve your account first.",
              )}
            </Banner>
          </div>
        ) : null}
        <GroupTitle>{t(ACCOUNT_SECTION.title)}</GroupTitle>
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
        {ACCOUNT_SECTION.items
          .filter(
            (item) => pressBuyers || !PRESS_BUYER_PANES.includes(item.pane),
          )
          .map(row)}
        <GroupTitle>{t("settingsAppSection")}</GroupTitle>
        <SettingsRow
          icon={APPEARANCE_ITEM.icon}
          title={t(APPEARANCE_ITEM.title)}
          value={t(THEME_LABEL[preference])}
          href={APPEARANCE_ITEM.href}
          selected={active === "appearance"}
          testId="settings-row-appearance"
        />
        <SettingsRow
          icon={BODY_ITEM.icon}
          title={t(BODY_ITEM.title)}
          subtitle={BODY_ITEM.subtitle ? t(BODY_ITEM.subtitle) : undefined}
          value={
            auth.account ? t(BODY_LABEL[bodyChoiceOf(auth.account)]) : undefined
          }
          valueLoading={!auth.account}
          href={BODY_ITEM.href}
          selected={active === "body"}
          testId="settings-row-body"
        />
        <SettingsRow
          icon={HEIGHT_ICON}
          title={t("Height Unit")}
          subtitle={t("Enter and show your height")}
          trailing={
            <div className="flex shrink-0 items-center gap-1">
              <UnitSwitch system={unit} onChange={setUnit} />
              {/* Keeps the switch's right edge on the chevron column of the
                  rows above and below. */}
              <span aria-hidden className="w-4 shrink-0" />
            </div>
          }
          wrap={false}
          chevron={false}
        />
        <SettingsRow
          icon={HELP_ICON}
          title={t("Help and Support")}
          href={HELP_HREF}
          selected={active === "help"}
          testId="settings-row-help"
        />
        <GroupTitle>{t(DESIGNER_SECTION.title)}</GroupTitle>
        {payoutsAvailable(auth.account)
          ? designerItems.map(row)
          : designerItems
              .filter((item) => item.pane !== "payout")
              .map((item) =>
                item.pane === "designer" && auth.account?.designer.enabled
                  ? row({
                      ...item,
                      title: N_("Designer Profile"),
                      subtitle: N_("Payouts aren't available on this account"),
                    })
                  : row(item),
              )}
      </div>
      {/* From 880 the rows scroll above Log Out, which rests whole at the
          column's foot. */}
      <div className="pb-6 min-[880px]:shrink-0 min-[880px]:border-t min-[880px]:border-border min-[880px]:pb-0">
        <SettingsRow
          icon={ArrowLeft}
          title={t("Log Out")}
          chevron={false}
          testId="settings-log-out"
          onClick={() => setConfirmingLogOut(true)}
        />
      </div>
      <ConfirmDialog
        open={confirmingLogOut}
        onOpenChange={setConfirmingLogOut}
        title={t("settingsLogOutConfirmTitle")}
        body={t("settingsLogOutConfirmBody")}
        confirmLabel={t("Log Out")}
        testId="settings-log-out-confirm"
        confirmTestId="settings-log-out-confirm-action"
        onConfirm={async () => {
          await auth.signOut();
          router.replace("/signin");
        }}
      />
    </nav>
  );
}
