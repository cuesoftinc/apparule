"use client";

// Profile Location (B7, X-10 tier 1): city and state (optional) recommend
// nearby designers, the country is needed for payouts and pricing; none of it
// is shown on the profile. No country is assumed: a city or state waits for
// one, and a country alone is a location (payouts need only it). The countries are the API's (GET /countries).
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Field } from "@/components/ui/FormRow";
import { Input } from "@/components/ui/Input";
import clsx from "clsx";
import { useState } from "react";
import { useRouter } from "next/navigation";
import type { ProfileLocation } from "@/models";
import { safeReturnPath } from "@/lib/return-path";
import { Button } from "@/components/ui/Button";
import { Select } from "@/components/ui/Select";
import { useToasts } from "../toast-context";
import { PANE_FORM } from "./PaneParts";
import { PaneFormSkeleton } from "./PaneParts";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";
import { useCountries } from "@/controllers/use-countries";
import { countryOptions } from "@/models/entities/reference";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

/** The select's first option: no country, so no location unless named. */
const NO_COUNTRY = "none";

export function LocationPane() {
  const t = useT();
  const { account, loading, error, reload, updateAccount } = useSettingsData();
  const router = useRouter();
  const { showToast } = useToasts();
  const [draft, setDraft] = useState<Partial<ProfileLocation> | null>(null);
  const [saving, setSaving] = useState(false);
  const [saveError, setSaveError] = useState(false);
  const countries = useCountries();

  const value: Partial<ProfileLocation> =
    draft ?? account?.profile_location ?? {};
  const edit = (patch: Partial<ProfileLocation>) => {
    setSaveError(false);
    setDraft({ ...value, ...patch });
  };
  const named = Boolean(value.city?.trim() || value.state?.trim());
  const complete = Boolean(value.country) || !named;

  const save = async () => {
    setSaving(true);
    setSaveError(false);
    try {
      const city = value.city?.trim() ?? "";
      const state = value.state?.trim() ?? "";
      await updateAccount({
        profile_location: value.country
          ? {
              city: city || state,
              state: state || city,
              country: value.country,
            }
          : null,
      });
      setDraft(null);
      showToast({ kind: "success", message: N_("Location saved") });
      const next = new URLSearchParams(window.location.search).get("next");
      if (next && value.country) router.push(safeReturnPath(next));
    } catch {
      setSaveError(true);
    } finally {
      setSaving(false);
    }
  };

  return (
    <section
      aria-label={t("Profile Location")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="location-pane"
    >
      <PageHeader
        title={t("Profile Location")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {loading ? (
        <PaneFormSkeleton intro={2} fields={3} />
      ) : error || !account ? (
        <ErrorState
          fill
          title={t("Couldn't load your location")}
          onRetry={() => void reload()}
        />
      ) : (
        <form
          className={clsx(
            "flex flex-col gap-3 px-page pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
          onSubmit={(e) => {
            e.preventDefault();
            if (draft !== null && complete && !saving) void save();
          }}
        >
          <p className="text-body-lg text-text-2">
            {t(
              "Your country is used for prices and payouts and is never shown publicly. City and state are optional and only help recommend designers near you.",
            )}
          </p>
          <Field label={t("City")}>
            {({ id }) => (
              <Input
                id={id}
                value={value.city ?? ""}
                autoComplete="address-level2"
                onChange={(e) => edit({ city: e.target.value })}
              />
            )}
          </Field>
          <Field label={t("State")}>
            {({ id }) => (
              <Input
                id={id}
                value={value.state ?? ""}
                autoComplete="address-level1"
                onChange={(e) => edit({ state: e.target.value })}
              />
            )}
          </Field>
          <Field label={t("Country")}>
            {() => (
              <Select
                searchable
                aria-label={t("Country")}
                options={[
                  { value: NO_COUNTRY, label: N_("Not set") },
                  ...countryOptions(countries, value.country),
                ]}
                value={value.country || undefined}
                placeholder={t("Select your country")}
                onValueChange={(country) =>
                  edit({
                    country: country === NO_COUNTRY ? undefined : country,
                  })
                }
              />
            )}
          </Field>
          {saveError ? (
            <p role="alert" className="text-caption text-error">
              {t("Couldn't save your location. Try again.")}
            </p>
          ) : null}
          <Button
            type="submit"
            kind="primary"
            disabled={draft === null || !complete}
            loading={saving}
            className="w-full"
          >
            {t("Save Location")}
          </Button>
        </form>
      )}
    </section>
  );
}
