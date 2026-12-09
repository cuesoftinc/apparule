"use client";

// Spend Bar (Figma): "₦8,400 of ₦12,500 spent" over a progress track.
import { formatMoney } from "@/lib/format";
import { spendPercent } from "./ads-format";
import { useT } from "@/i18n/I18nProvider";

export function SpendBar({
  spentMinor,
  budgetMinor,
  currency,
}: {
  spentMinor: number;
  budgetMinor: number;
  currency: string;
}) {
  const t = useT();
  const percent = spendPercent({
    spent_minor: spentMinor,
    budget_minor: budgetMinor,
  });
  return (
    <div data-testid="spend-bar" className="flex flex-col gap-2">
      <div className="flex items-baseline justify-between text-caption font-semibold text-text">
        <span className="tnum">
          {formatMoney(spentMinor, currency)} {t("of")}{" "}
          {formatMoney(budgetMinor, currency)} {t("spent")}
        </span>
        <span className="tnum">{percent}%</span>
      </div>
      <div
        role="progressbar"
        aria-label={t("Budget spent")}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={percent}
        className="h-2 overflow-hidden rounded-pill bg-border"
      >
        <div
          className="h-full rounded-pill bg-accent transition-[width] duration-300 ease-standard motion-reduce:transition-none"
          style={{ width: `${percent}%` }}
        />
      </div>
    </div>
  );
}
