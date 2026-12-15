"use client";

// Choose Currency (Figma): a searchable list of the currencies ads are sold
// in, one radio row each.
import { BareInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Search } from "@/components/icons";
import { useMemo, useState } from "react";
import { Sheet } from "@/components/ui/Sheet";
import { currencySymbol } from "@/lib/format";
import { SearchClearButton } from "@/components/ui/SearchClearButton";
import { CURRENCY_NAMES, currencyRowTitle } from "./ads-format";
import { useT } from "@/i18n/I18nProvider";

export function AdsCurrencyDialog({
  open,
  onOpenChange,
  currencies,
  value,
  onSelect,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  currencies: string[];
  value: string;
  onSelect: (currency: string) => void;
}) {
  const t = useT();
  const [query, setQuery] = useState("");
  const rows = useMemo(() => {
    const q = query.trim().toLowerCase();
    return currencies.filter((code) => {
      if (!q) return true;
      const names = CURRENCY_NAMES[code];
      return [code, names?.short, names?.long, currencySymbol(code)]
        .filter(Boolean)
        .some((text) => String(text).toLowerCase().includes(q));
    });
  }, [currencies, query]);

  return (
    <Sheet
      open={open}
      onOpenChange={(next) => {
        if (!next) setQuery("");
        onOpenChange(next);
      }}
      title={t("Choose Currency")}
      centered
    >
      <div className="flex flex-col gap-2">
        <div className="flex h-11 items-center gap-2 rounded-card bg-raised ps-3 pe-1 focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent">
          <Search size={18} className="shrink-0 text-text-2" aria-hidden />
          <BareInput
            type="text"
            role="searchbox"
            aria-label={t("Search currencies")}
            placeholder={t("Search")}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            autoComplete="off"
            enterKeyHint="search"
            className="h-full min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
          />
          {query.length > 0 ? (
            <SearchClearButton size={18} onClear={() => setQuery("")} />
          ) : null}
        </div>
        <div
          role="radiogroup"
          aria-label={t("Currency")}
          className="flex flex-col"
        >
          {rows.length === 0 ? (
            <p className="py-6 text-center text-body text-text-2">
              {t("No currency matches your search")}
            </p>
          ) : (
            rows.map((code) => {
              const selected = code === value;
              return (
                <Pressable
                  key={code}
                  type="button"
                  role="radio"
                  aria-checked={selected}
                  onClick={() => {
                    onSelect(code);
                    setQuery("");
                    onOpenChange(false);
                  }}
                  className="flex min-h-[64px] cursor-pointer items-center gap-3 border-b border-border text-start transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
                >
                  <span
                    aria-hidden
                    className={clsx(
                      "grid size-5 shrink-0 place-items-center rounded-pill border-2",
                      selected ? "border-accent" : "border-line-strong",
                    )}
                  >
                    {selected ? (
                      <span className="size-2.5 rounded-pill bg-accent" />
                    ) : null}
                  </span>
                  <span className="flex flex-col">
                    <span className="text-body font-semibold text-text">
                      {currencyRowTitle(code)}
                    </span>
                    <span className="text-caption text-text-2">
                      {CURRENCY_NAMES[code]?.picker ?? code} ·{" "}
                      {currencySymbol(code)}
                    </span>
                  </span>
                </Pressable>
              );
            })
          )}
        </div>
      </div>
    </Sheet>
  );
}
