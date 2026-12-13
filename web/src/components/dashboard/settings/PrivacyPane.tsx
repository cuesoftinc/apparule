"use client";

// Privacy and Consent (B7, data-model.md §4): the opt-in switches (model
// training is off until granted, each grant or withdrawal a new record, and
// never available under 18), the blocked accounts with Unblock, the consent
// history and the capture-data retention note.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useRouter } from "next/navigation";
import {
  Camera,
  FileText,
  Link2,
  MapPin,
  Ruler,
  Users,
  type IconComponent,
} from "@/components/icons";
import type { ConsentRecord, PrivacyPrefs } from "@/models";
import { Switch } from "@/components/ui/Switch";
import { useToasts } from "../toast-context";
import { BlockedAccountsSection } from "./BlockedAccountsSection";
import { RowsSkeleton } from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";
import { CAPTURE_PHOTOS_NOTE } from "@/lib/account-deletion";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { pickLocale } from "@/i18n/active";
import { ErrorState } from "@/components/ui/ErrorState";

const DAY = () =>
  new Intl.DateTimeFormat(pickLocale("en-GB"), {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: "UTC",
  });

const HISTORY_ICON: Record<string, IconComponent> = {
  "Terms and Privacy Policy": FileText,
  "Measurement Capture": Camera,
  "Help Improve Measurements": Ruler,
};

/** Terms and privacy are one line; capture consent and model training are their own. */
export function historyRows(
  consent: ConsentRecord[],
): { title: string; accepted_at: string; withdrawn?: boolean }[] {
  const latest = (docs: ConsentRecord["document"][]) =>
    consent
      .filter((c) => docs.includes(c.document))
      .map((c) => c.accepted_at)
      .sort()
      .at(-1);
  const terms = latest(["tos", "privacy"]);
  const capture = latest(["capture"]);
  const training = consent
    .filter((c) => c.document === "model_training")
    .sort((a, b) => a.accepted_at.localeCompare(b.accepted_at))
    .at(-1);
  return [
    ...(terms
      ? [{ title: N_("Terms and Privacy Policy"), accepted_at: terms }]
      : []),
    ...(capture
      ? [{ title: N_("Measurement Capture"), accepted_at: capture }]
      : []),
    ...(training
      ? [
          {
            title: N_("Help Improve Measurements"),
            accepted_at: training.accepted_at,
            withdrawn: training.granted === false,
          },
        ]
      : []),
  ];
}

export function PrivacyPane() {
  const t = useT();
  const { account, consent, loading, error, reload, setPrivacyPref } =
    useSettingsData();
  const router = useRouter();
  const { showToast } = useToasts();
  const toggle = (key: keyof PrivacyPrefs, value: boolean) =>
    setPrivacyPref(key, value).catch(() =>
      showToast({ kind: "error", message: N_("Couldn't save the preference") }),
    );
  const history = historyRows(consent);
  // Under 18 can never grant model training; the switch is shown off and locked.
  const teen = account?.age_band === "13_17";

  return (
    <section
      aria-label={t("Privacy and Consent")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="privacy-pane"
    >
      <PageHeader
        title={t("Privacy and Consent")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {loading ? (
        <RowsSkeleton sections={[5, 2]} trailing="switch" />
      ) : error || !account ? (
        <ErrorState
          fill
          title={t("Couldn't load privacy settings")}
          onRetry={() => void reload()}
        />
      ) : (
        <div className="flex flex-col">
          <GroupTitle>{t("Consent")}</GroupTitle>
          <SettingsRow
            icon={MapPin}
            title={t("privacyNearbyToggle")}
            subtitle={t("privacyNearbyHelper")}
            trailing={
              <Switch
                aria-label={t("privacyNearbyToggle")}
                checked={account.privacy_prefs.nearby_recommendations}
                onCheckedChange={(v) => toggle("nearby_recommendations", v)}
              />
            }
          />
          <SettingsRow
            icon={Ruler}
            title={t("Help Improve Measurements")}
            subtitle={t(
              teen
                ? "Only accounts aged 18 and over can switch this on."
                : "Use my photos and measurements to train the model. Off until you turn it on, and you can withdraw at any time.",
            )}
            trailing={
              <Switch
                aria-label={t("Help Improve Measurements")}
                checked={!teen && account.privacy_prefs.model_training}
                disabled={teen}
                onCheckedChange={(v) => toggle("model_training", v)}
              />
            }
          />
          <SettingsRow
            icon={Link2}
            title={t("Share Links")}
            subtitle={t("Let people open looks you share by link")}
            trailing={
              <Switch
                aria-label={t("Share Links")}
                checked={account.privacy_prefs.share_links}
                onCheckedChange={(v) => toggle("share_links", v)}
              />
            }
          />
          <SettingsRow
            icon={Users}
            title={t("Appear on Guest Lists")}
            subtitle={t(
              "Let other guests see you on the guest list of events you go to",
            )}
            trailing={
              <Switch
                aria-label={t("Appear on Guest Lists")}
                checked={account.privacy_prefs.appear_on_guest_lists}
                onCheckedChange={(v) => toggle("appear_on_guest_lists", v)}
              />
            }
          />
          <BlockedAccountsSection />
          <GroupTitle>{t("Consent History")}</GroupTitle>
          {history.length === 0 ? (
            <p className="px-page py-2 text-body text-text-2">
              {t("No consent records yet.")}
            </p>
          ) : (
            <ul data-testid="consent-history">
              {history.map((row) => (
                <li key={row.title}>
                  <SettingsRow
                    icon={HISTORY_ICON[row.title] ?? FileText}
                    title={row.title}
                    subtitle={t(
                      row.withdrawn ? "Withdrawn {value}" : "Accepted {value}",
                      { value: DAY().format(new Date(row.accepted_at)) },
                    )}
                  />
                </li>
              ))}
            </ul>
          )}
          <p className="px-page pt-3 text-caption text-text-2">
            {CAPTURE_PHOTOS_NOTE}{" "}
            {t("Measurements stay in your vault until you delete them.")}
          </p>
        </div>
      )}
    </section>
  );
}
