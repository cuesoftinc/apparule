"use client";

// The two choosers of the event form: where it happens (a venue or online)
// and the fashion week it belongs to. Designed dialogs, no native select.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { useState } from "react";
import { TextField } from "@/components/ui/FormFields";
import { FormRow } from "@/components/ui/FormRow";
import { Select } from "@/components/ui/Select";
import { useCountries } from "@/controllers/use-countries";
import { countryOf, countryOptions } from "@/models/entities/reference";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { Switch } from "@/components/ui/Switch";
import type { FashionWeek, Venue } from "@/models/entities/live";
import { weekLine } from "./live-format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

export interface Place {
  online: boolean;
  venue: Venue;
}

/** A new event's place: nothing named, no country assumed (C72). */
export const NO_PLACE: Place = {
  online: false,
  venue: { name: "", city: "", country: "" },
};

export function placeLabel(place: Place): string {
  if (place.online) return tNow("Online");
  return [place.venue.name, place.venue.city].filter(Boolean).join(", ");
}

function PlaceForm({
  initial,
  onApply,
}: {
  initial: Place;
  onApply: (place: Place) => void;
}) {
  const t = useT();
  const [online, setOnline] = useState(initial.online);
  const countries = useCountries();
  const [venue, setVenue] = useState(initial.venue);
  // A country saved by name (older events) reads as its code.
  const country = countryOf(countries, venue.country)?.code ?? venue.country;
  // A venue needs its name, city and country, as the API does.
  const ready =
    online || [venue.name, venue.city, country].every((v) => v.trim() !== "");
  return (
    <form
      className="flex flex-col gap-3"
      onSubmit={(e) => {
        e.preventDefault();
        if (ready) onApply({ online, venue: { ...venue, country } });
      }}
    >
      <div className="flex items-center justify-between gap-3 py-1">
        <span className="text-body text-text">{t("Online Event")}</span>
        <Switch
          aria-label={t("Online Event")}
          checked={online}
          onCheckedChange={setOnline}
        />
      </div>
      {online ? null : (
        <>
          <TextField
            label={t("Venue")}
            value={venue.name}
            autoFocus
            onChange={(e) => setVenue({ ...venue, name: e.target.value })}
          />
          <TextField
            label={t("City")}
            value={venue.city}
            onChange={(e) => setVenue({ ...venue, city: e.target.value })}
          />
          <FormRow label={t("Country")}>
            <Select
              aria-label={t("Country")}
              options={countryOptions(countries, country)}
              value={country || undefined}
              onValueChange={(code) => setVenue({ ...venue, country: code })}
              placeholder={t("Select your country")}
              disabled={countries === null}
            />
          </FormRow>
        </>
      )}
      <Button type="submit" className="mt-2 w-full" disabled={!ready}>
        {t("Done")}
      </Button>
    </form>
  );
}

export function PlaceDialog({
  open,
  onOpenChange,
  value,
  onApply,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  value: Place;
  onApply: (place: Place) => void;
}) {
  const t = useT();
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Location")}
      centered
    >
      {open ? (
        <PlaceForm
          initial={value}
          onApply={(place) => {
            onApply(place);
            onOpenChange(false);
          }}
        />
      ) : null}
    </Sheet>
  );
}

/** The weeks an event can still join: not ended, soonest first; the event's own week stays. */
export function joinableWeeks(
  weeks: FashionWeek[],
  chosen: string | null,
  today = new Date().toISOString().slice(0, 10),
): FashionWeek[] {
  return weeks
    .filter((w) => w.ends_on >= today || w.slug === chosen)
    .sort((a, b) => a.starts_on.localeCompare(b.starts_on));
}

export function FashionWeekDialog({
  open,
  onOpenChange,
  weeks,
  value,
  onSelect,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  weeks: FashionWeek[];
  /** The chosen week's slug, or null for none. */
  value: string | null;
  onSelect: (slug: string | null) => void;
}) {
  const t = useT();
  const rows: { slug: string | null; title: string; line?: string }[] = [
    { slug: null, title: N_("None") },
    ...joinableWeeks(weeks, value).map((w) => ({
      slug: w.slug,
      title: w.name,
      line: weekLine(w),
    })),
  ];
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Fashion Week")}
      centered
    >
      <ul
        role="radiogroup"
        aria-label={t("Fashion week")}
        className="flex flex-col"
      >
        {rows.map((row) => (
          <li key={row.slug ?? "none"}>
            <Pressable
              type="button"
              role="radio"
              aria-checked={row.slug === value}
              onClick={() => {
                onSelect(row.slug);
                onOpenChange(false);
              }}
              className="flex w-full cursor-pointer items-center gap-3 rounded-card px-2 py-3 text-start transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
            >
              <span
                aria-hidden
                className={clsx(
                  "grid size-5 shrink-0 place-items-center rounded-pill border-2",
                  row.slug === value ? "border-accent" : "border-line-strong",
                )}
              >
                {row.slug === value ? (
                  <span className="size-2.5 rounded-pill bg-accent" />
                ) : null}
              </span>
              <span className="min-w-0">
                <span className="block truncate text-body font-semibold text-text">
                  {row.title}
                </span>
                {row.line ? (
                  <span className="tnum block truncate text-caption text-text-2">
                    {row.line}
                  </span>
                ) : null}
              </span>
            </Pressable>
          </li>
        ))}
      </ul>
    </Sheet>
  );
}
