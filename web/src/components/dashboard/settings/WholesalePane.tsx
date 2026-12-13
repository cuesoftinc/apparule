"use client";

// A designer's wholesale terms: whether buyers see the collection, the
// minimum order and the lead time.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Tag } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Switch } from "@/components/ui/Switch";
import { useWholesaleSettings } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { WholesaleTerms } from "@/models/entities/trade";
import { WholesaleLooks } from "./WholesaleLooks";
import { EmptyState } from "@/components/ui/EmptyState";
import { RowsSkeleton } from "./PaneParts";
import { SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { TextLine } from "./TradeParts";
import { ErrorState } from "@/components/ui/ErrorState";

function TermsForm({ initial }: { initial: WholesaleTerms }) {
  const t = useT();
  const settings = useWholesaleSettings();
  const [enabled, setEnabled] = useState(initial.enabled);
  const [units, setUnits] = useState(String(initial.min_order_units));
  const [lead, setLead] = useState(String(initial.lead_time_days));
  const [terms, setTerms] = useState(initial.terms);
  const [invalid, setInvalid] = useState(false);
  return (
    <div className="flex flex-col pb-6">
      <p className="px-page pt-2 text-body text-text-2">
        {t("wholesaleSettingsIntro")}
      </p>
      {invalid ? (
        <div className="px-page pt-2">
          <Banner tone="warn">{t("wholesaleSettingsInvalid")}</Banner>
        </div>
      ) : null}
      {settings.failure ? (
        <div className="px-page pt-2">
          <Banner tone="warn">{t("wholesaleSettingsSaveFailed")}</Banner>
        </div>
      ) : null}
      <SettingsRow
        icon={Tag}
        title={t("wholesaleEnabled")}
        subtitle={t("wholesaleEnabledMeta")}
        wrapSubtitle
        trailing={
          <Switch
            aria-label={t("wholesaleEnabled")}
            checked={enabled}
            onCheckedChange={setEnabled}
          />
        }
      />
      <div className="flex flex-col gap-3 px-page pt-3">
        <TextLine
          label={t("wholesaleMinOrderField")}
          value={units}
          onChange={setUnits}
          type="number"
        />
        <TextLine
          label={t("wholesaleLeadField")}
          value={lead}
          onChange={setLead}
          type="number"
        />
        <TextLine
          label={t("wholesaleTermsField")}
          value={terms}
          onChange={setTerms}
          maxLength={1000}
          multiline
        />
        <Button
          loading={settings.busy}
          onClick={() => {
            const u = Number(units);
            const l = Number(lead);
            if (
              !Number.isInteger(u) ||
              !Number.isInteger(l) ||
              u < 1 ||
              l < 1
            ) {
              return setInvalid(true);
            }
            setInvalid(false);
            void settings.save({
              ...initial,
              enabled,
              min_order_units: u,
              lead_time_days: l,
              terms: terms.trim(),
            });
          }}
        >
          {t("pressSave")}
        </Button>
      </div>
    </div>
  );
}

function DesignerWholesale() {
  const t = useT();
  const router = useRouter();
  const settings = useWholesaleSettings();
  return (
    <section
      aria-label={t("wholesaleSettingsTitle")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="wholesale-pane"
    >
      <PageHeader
        title={t("wholesaleSettingsTitle")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {settings.state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : settings.state.status !== "ready" ? (
        <ErrorState
          fill
          title={t("wholesaleSettingsLoadFailed")}
          onRetry={settings.reload}
        />
      ) : (
        <>
          <TermsForm initial={settings.state.data} />
          <WholesaleLooks />
        </>
      )}
    </section>
  );
}

/** Wholesale terms belong to a designer; a shopper reads where they start. */
export function WholesalePane() {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  if (account?.designer.enabled === true) return <DesignerWholesale />;
  return (
    <section
      aria-label={t("wholesaleSettingsTitle")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="wholesale-pane"
    >
      <PageHeader
        title={t("wholesaleSettingsTitle")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      <EmptyState
        context="notice"
        role="status"
        icon={Tag}
        className="flex-1 justify-center"
        line={t(
          "Wholesale terms are for designer profiles. Become a designer to set what buyers see.",
        )}
        ctaLabel={t("Become a Designer")}
        onCta={() => router.push("/dashboard/settings/designer")}
      />
    </section>
  );
}
