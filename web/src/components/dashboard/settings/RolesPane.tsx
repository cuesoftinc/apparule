"use client";

// Account Roles (R2, R23, R24): Organiser (18 and over, a quiet reason for a
// minor) and Model, each a switch. Turning Model on points to the portfolio.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { CalendarDays, Camera, Newspaper, Store } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { Switch } from "@/components/ui/Switch";
import { useCapability } from "@/controllers/use-capabilities";
import { ROLE_BLURB, ROLE_LABEL, useRoles } from "@/controllers/use-roles";
import { useT } from "@/i18n/I18nProvider";
import type { AccountRole } from "@/models/entities/account";
import { RowsSkeleton } from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { ErrorState } from "@/components/ui/ErrorState";

const ICON = {
  organiser: CalendarDays,
  model: Camera,
  press: Newspaper,
  buyer: Store,
} as const;
const ORDER: AccountRole[] = ["organiser", "model"];

export function RolesPane() {
  const router = useRouter();
  const t = useT();
  const roles = useRoles();
  const pressBuyers = useCapability("press_buyers");
  const { state } = roles;

  return (
    <section
      aria-label={t("Account Roles")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="roles-pane"
    >
      <PageHeader
        title={t("Account Roles")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {state.status === "loading" ? (
        <RowsSkeleton sections={[2]} trailing="switch" />
      ) : state.status !== "ready" ? (
        <ErrorState
          fill
          title={t("Couldn't load your roles")}
          onRetry={() => roles.reload()}
        />
      ) : (
        <div className="flex flex-col">
          {roles.failure ? (
            <div className="px-page pb-2" data-testid="roles-failure">
              <Banner tone="warn">{roles.failure}</Banner>
            </div>
          ) : null}
          <GroupTitle>{t("Roles")}</GroupTitle>
          {ORDER.map((role) => {
            const blocked = roles.blockedReason(role);
            const on = roles.roles.includes(role);
            return (
              <SettingsRow
                key={role}
                icon={ICON[role]}
                title={ROLE_LABEL[role]}
                subtitle={blocked ?? ROLE_BLURB[role]}
                wrapSubtitle
                testId={`role-row-${role}`}
                trailing={
                  <Switch
                    aria-label={ROLE_LABEL[role]}
                    checked={on}
                    disabled={(blocked !== null && !on) || roles.busy === role}
                    onCheckedChange={(next) =>
                      void (next ? roles.enable(role) : roles.disable(role))
                    }
                  />
                }
              />
            );
          })}
          {pressBuyers ? (
            <>
              <SettingsRow
                icon={Newspaper}
                title={t("rolesPressTitle")}
                subtitle={
                  roles.isPress ? t("rolesPressOn") : t("rolesPressMeta")
                }
                wrapSubtitle
                href="/dashboard/settings/press"
                testId="role-row-press"
              />
              <SettingsRow
                icon={Store}
                title={t("rolesBuyerTitle")}
                subtitle={
                  roles.isBuyer ? t("rolesBuyerOn") : t("rolesBuyerMeta")
                }
                wrapSubtitle
                href="/dashboard/settings/buyer"
                testId="role-row-buyer"
              />
            </>
          ) : null}
          {roles.isModel ? (
            <p className="px-page pt-3 text-caption text-text-2">
              <Link
                href="/dashboard/models/edit"
                className="cursor-pointer font-semibold text-link hover:underline active:opacity-70"
              >
                {t("Edit your portfolio")}
              </Link>{" "}
              {t("so designers and organisers can find and book you.")}
            </p>
          ) : null}
        </div>
      )}
    </section>
  );
}
