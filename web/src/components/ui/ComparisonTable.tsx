// ComparisonTable — design.md §8.2b Home section kit: Cloud vs OSS + CTA
// row (pages.md A9: Cloud column ends in Try Cloud, OSS column in Self
// Host → docs quickstart). Figma master 143:2 (enriched landing, 2026-07-18):
// icon/check (success) = included, icon/x (text-2) = not available; 100px
// rows, 140px CTA columns closing in "Start on Cloud" / "Self-Host It".
import clsx from "clsx";
import { Check, X } from "@/components/icons";
import { Button } from "./Button";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export interface ComparisonRow {
  feature: string;
  cloud: boolean | string;
  oss: boolean | string;
}

// The Figma master's row set (143:9–143:59) — capability rows only, no
// invented pricing (accuracy standard).
const DEFAULT_ROWS: ComparisonRow[] = [
  { feature: N_("Instant setup"), cloud: true, oss: false },
  { feature: N_("Automatic updates"), cloud: true, oss: false },
  { feature: N_("Custom domain"), cloud: true, oss: true },
  { feature: N_("Runs on your infrastructure"), cloud: false, oss: true },
  { feature: N_("Offline / air-gapped"), cloud: false, oss: true },
  { feature: N_("Priority support & SLA"), cloud: true, oss: false },
];

function Cell({ value }: { value: boolean | string }) {
  const t = useT();
  if (value === true)
    return (
      <Check
        size={24}
        className="mx-auto text-success"
        aria-label={t("Included")}
      />
    );
  if (value === false)
    return (
      <X
        size={24}
        className="mx-auto text-text-2"
        aria-label={t("Not included")}
      />
    );
  return <span className="text-caption text-text-2">{value}</span>;
}

export interface ComparisonTableProps {
  rows?: ComparisonRow[];
  onTryCloud?: () => void;
  onSelfHost?: () => void;
  className?: string;
}

export function ComparisonTable({
  rows = DEFAULT_ROWS,
  onTryCloud,
  onSelfHost,
  className,
}: ComparisonTableProps) {
  const t = useT();
  return (
    <div
      className={clsx(
        "w-full max-w-[640px] overflow-hidden rounded-card border border-border bg-bg-elev",
        className,
      )}
    >
      {/* Wide-table rule (P1 mobile pass): below the table's min-content
          width the inner container scrolls horizontally within the card —
          the document itself never side-scrolls. */}
      <div className="overflow-x-auto">
        <table className="w-full border-collapse text-body">
          <thead>
            <tr className="border-b border-border text-start">
              {/* Figma master: Feature reads Caption/13 Semi Bold in text-2 */}
              <th className="h-25 px-6 text-caption font-semibold text-text-2">
                {t("Feature")}
              </th>
              <th className="h-25 w-35 text-center text-body-lg font-semibold text-text">
                {t("Cloud")}
              </th>
              <th className="h-25 w-35 px-6 ps-0 text-center text-body-lg font-semibold text-text">
                {t("Self-host")}
              </th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.feature} className="border-b border-border">
                <td className="h-25 px-6 text-text">{row.feature}</td>
                <td className="h-25 text-center">
                  <Cell value={row.cloud} />
                </td>
                <td className="h-25 px-6 ps-0 text-center">
                  <Cell value={row.oss} />
                </td>
              </tr>
            ))}
            <tr data-testid="cta-row">
              <td className="h-25 px-6" />
              <td className="h-25 text-center">
                <Button kind="primary" size="sm" onClick={onTryCloud}>
                  {t("Start on Cloud")}
                </Button>
              </td>
              <td className="h-25 px-6 ps-0 text-center">
                <Button kind="secondary" size="sm" onClick={onSelfHost}>
                  {t("Self-Host It")}
                </Button>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
  );
}
