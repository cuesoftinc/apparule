"use client";

// DiscoverFiltersDialog — the Filters card of Discover (ruling D93, Figma
// "Discover · Filters"): Fits You switch, Category chips, Price (currency
// chips then the three bands, written with the currency's symbol, C60), City
// chips from the designers in the results, Sort By chips; Reset and Show
// Results at the foot. Edits stay a draft until Show Results.
import { Pressable } from "@/components/ui/Pressable";
import { useLayoutEffect, useRef, useState } from "react";
import { User } from "@/components/icons";
import { Button } from "@/components/ui/Button";
import { Chip } from "@/components/ui/Chip";
import { Sheet } from "@/components/ui/Sheet";
import { Switch } from "@/components/ui/Switch";
import { currencySymbol, formatMoney } from "@/lib/format";
import type { FxTable } from "@/models/entities/fx";
import {
  bandLabel,
  CHIP_LABELS,
  DEFAULT_FILTERS,
  SORT_LABELS,
  type DiscoverFilters,
  type ExploreCategory,
  type ExploreSort,
  type PriceBand,
} from "@/lib/discover-filters";
import { useT } from "@/i18n/I18nProvider";

const CATEGORIES: Exclude<ExploreCategory, "all">[] = [
  "women",
  "men",
  "ankara",
  "asoOke",
];
/** A currency's English name from the browser's own data, else its code. */
function currencyName(code: string): string {
  try {
    return new Intl.DisplayNames(["en"], { type: "currency" }).of(code) ?? code;
  } catch {
    return code;
  }
}
const BANDS: PriceBand[] = ["budget", "mid", "premium"];

/** Wraps a row of chips into equal lines, so the last line is never a lone chip. */
function BalancedRow({
  className,
  children,
  ...rest
}: React.HTMLAttributes<HTMLDivElement>) {
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const row = ref.current;
    const parent = row?.parentElement;
    if (!row || !parent) return;
    const fit = () => {
      row.style.maxWidth = "";
      const kids = [...row.children] as HTMLElement[];
      const gap = parseFloat(getComputedStyle(row).columnGap) || 0;
      const widths = kids.map((k) => k.getBoundingClientRect().width);
      const total = widths.reduce((a, b) => a + b, 0) + gap * (kids.length - 1);
      const room = row.clientWidth;
      if (total <= room) return;
      // The narrowest width that still wraps into the same number of lines.
      const linesAt = (width: number) => {
        let count = 1;
        let used = 0;
        for (const w of widths) {
          if (used > 0 && used + gap + w > width) {
            count += 1;
            used = w;
          } else {
            used += (used > 0 ? gap : 0) + w;
          }
        }
        return count;
      };
      // The lines the row takes at its full width: the rows are balanced inside that count.
      const lines = linesAt(room);
      let width = Math.max(...widths, total / lines);
      while (width < room && linesAt(width) > lines) width += 1;
      // A pixel over, so chips with fractional widths still fit the counted lines.
      row.style.maxWidth = `${Math.min(room, Math.ceil(width) + 1)}px`;
    };
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(parent);
    // A chip widens when the web font replaces the fallback: fit again, or the last line is a lone chip.
    for (const kid of row.children) observer.observe(kid);
    void document.fonts?.ready.then(fit);
    return () => observer.disconnect();
  }, [children]);
  return (
    <div ref={ref} className={className} {...rest}>
      {children}
    </div>
  );
}
const SORTS = Object.keys(SORT_LABELS) as ExploreSort[];

function Section({
  title,
  children,
}: {
  title: string;
  children: React.ReactNode;
}) {
  return (
    <section className="flex flex-col gap-5 pt-7">
      <h3 className="font-sans text-body font-semibold leading-[22px] text-text">
        {title}
      </h3>
      {children}
    </section>
  );
}

export interface DiscoverFiltersDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  filters: DiscoverFilters;
  /** Cities of the designers in the loaded results. */
  cities: string[];
  /** The viewer's own city, the label of the place chip; null when unknown. */
  viewerCity: string | null;
  /** The band currency a fresh draft starts on (the viewer's own); null leaves the pick to the viewer. */
  bandCurrency?: string | null;
  /** The currencies the price row offers (the API's rates); none leaves the row out. */
  currencies?: string[];
  /** The API's rates the band edges are read at. */
  rates?: FxTable | null;
  onApply: (filters: DiscoverFilters) => void;
}

export function DiscoverFiltersDialog({
  open,
  onOpenChange,
  filters,
  cities,
  viewerCity,
  bandCurrency = null,
  currencies = [],
  rates = null,
  onApply,
}: DiscoverFiltersDialogProps) {
  const t = useT();
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Filters")}
      centered
      fullOnPhone
      size="filters"
    >
      {open ? (
        <FiltersBody
          // A fresh draft each time the card opens.
          initial={filters}
          cities={cities}
          viewerCity={viewerCity}
          bandCurrency={bandCurrency}
          currencies={currencies}
          rates={rates}
          onApply={(next) => {
            onApply(next);
            onOpenChange(false);
          }}
        />
      ) : null}
    </Sheet>
  );
}

function FiltersBody({
  initial,
  cities,
  viewerCity,
  bandCurrency,
  currencies,
  rates,
  onApply,
}: {
  initial: DiscoverFilters;
  cities: string[];
  viewerCity: string | null;
  bandCurrency: string | null;
  currencies: string[];
  rates: FxTable | null;
  onApply: (filters: DiscoverFilters) => void;
}) {
  const t = useT();
  const [draft, setDraft] = useState<DiscoverFilters>(() =>
    initial.currency === null
      ? { ...initial, currency: bandCurrency }
      : initial,
  );
  const set = (patch: Partial<DiscoverFilters>) =>
    setDraft((d) => ({ ...d, ...patch }));

  return (
    <div className="flex flex-col">
      <div className="flex items-center gap-3 pt-3">
        <User size={24} className="shrink-0 text-text" aria-hidden />
        <div className="min-w-0 flex-1">
          <p className="text-body text-text">{t("Fits You")}</p>
          <p className="text-micro text-text-2">
            {t("Rank by your measurements and city")}
          </p>
        </div>
        <Switch
          checked={draft.fitsYou}
          onCheckedChange={(fitsYou) => set({ fitsYou })}
          aria-label={t("Fits You")}
        />
      </div>

      <Section title={t("Category")}>
        <BalancedRow className="flex flex-wrap gap-x-2 gap-y-5">
          {CATEGORIES.map((key) => (
            <Chip
              key={key}
              label={CHIP_LABELS[key]}
              kind={draft.category === key ? "selected" : "default"}
              onClick={() =>
                set({ category: draft.category === key ? null : key })
              }
            />
          ))}
          <Chip
            label={viewerCity ?? t("Near Me")}
            kind={draft.nearMe ? "selected" : "default"}
            onClick={() => set({ nearMe: !draft.nearMe })}
          />
        </BalancedRow>
      </Section>

      {currencies.length > 0 ? (
        <Section title={t("Price")}>
          <BalancedRow
            role="group"
            aria-label={t("Currency")}
            className="flex flex-wrap gap-x-2 gap-y-5"
          >
            {currencies.map((code) => (
              <Pressable
                key={code}
                type="button"
                aria-label={currencyName(code)}
                aria-pressed={draft.currency === code}
                onClick={() => set({ currency: code })}
                className={
                  draft.currency === code
                    ? "grid h-[34px] min-w-[34px] cursor-pointer place-items-center rounded-pill bg-accent px-2.5 text-caption font-semibold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 motion-reduce:transition-none"
                    : "grid h-[34px] min-w-[34px] cursor-pointer place-items-center rounded-pill border border-border bg-bg-elev px-2.5 text-caption font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
                }
              >
                <span aria-hidden>{currencySymbol(code)}</span>
              </Pressable>
            ))}
          </BalancedRow>
          {draft.currency ? (
            <BalancedRow className="flex flex-wrap gap-x-2 gap-y-5">
              {BANDS.map((band) => {
                const label = draft.currency
                  ? bandLabel(band, draft.currency, formatMoney, rates)
                  : null;
                return label ? (
                  <Chip
                    key={band}
                    label={label}
                    kind={draft.band === band ? "selected" : "default"}
                    onClick={() =>
                      set({ band: draft.band === band ? null : band })
                    }
                  />
                ) : null;
              })}
            </BalancedRow>
          ) : null}
        </Section>
      ) : null}

      {cities.length > 0 ? (
        <Section title={t("City")}>
          <BalancedRow className="flex flex-wrap gap-x-2 gap-y-5">
            {cities.map((city) => (
              <Chip
                key={city}
                label={city}
                kind={draft.city === city ? "selected" : "default"}
                onClick={() => set({ city: draft.city === city ? null : city })}
              />
            ))}
          </BalancedRow>
        </Section>
      ) : null}

      <Section title={t("Sort By")}>
        <BalancedRow className="flex flex-wrap gap-x-2 gap-y-5">
          {SORTS.map((sort) => (
            <Chip
              key={sort}
              label={SORT_LABELS[sort]}
              kind={draft.sort === sort ? "selected" : "default"}
              onClick={() => set({ sort })}
            />
          ))}
        </BalancedRow>
      </Section>

      <div className="sticky -bottom-5 -mx-5 mt-8 grid grid-cols-2 gap-3 bg-bg-elev px-5 pb-5 pt-1">
        <Button
          kind="secondary"
          onClick={() =>
            setDraft({ ...DEFAULT_FILTERS, currency: bandCurrency })
          }
        >
          {t("Reset")}
        </Button>
        <Button onClick={() => onApply(draft)}>{t("Show Results")}</Button>
      </div>
    </div>
  );
}
