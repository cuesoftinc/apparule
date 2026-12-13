// The loading frame mirrors the loaded layout (Figma file A, Web pages 07
// "Vault · Loading"): the 3D Body column with its summary card (avatar, two
// lines, Retake) and the preview, the Measurements column with its banner,
// accuracy line and note, switches, rows on the loaded 47 px pitch with their rules and the Save
// block; the page and phone headers draw above it, as when loaded.
import { PREVIEW_ROW, STATS_GRID } from "./BodyPanel";
import { useT } from "@/i18n/I18nProvider";

const BLOCK = "rounded-card bg-border/50";

export function VaultSkeleton() {
  const t = useT();
  return (
    <div
      aria-busy="true"
      data-testid="vault-loading"
      className="grid gap-x-9 gap-y-4 md:gap-y-10 min-[900px]:grid-cols-[minmax(0,396px)_minmax(0,1fr)]"
    >
      <span className="sr-only">{t("Loading your measurements")}</span>
      <div aria-hidden className="hidden flex-col gap-3 md:flex">
        <div className="mb-1 flex min-h-10 items-center">
          <span className="font-display text-title font-semibold text-text">
            {t("Your 3D Body")}
          </span>
        </div>
        <div data-summary-card="" className="flex items-center gap-3">
          <span className="size-8 shrink-0 rounded-pill bg-border/50" />
          <span className="flex h-4 min-w-0 flex-1 items-center gap-2">
            <span className={`h-2.5 w-24 ${BLOCK}`} />
            <span className={`h-2.5 w-28 ${BLOCK}`} />
          </span>
        </div>
        <div className="flex items-center gap-2">
          <span className={`h-9 w-24 rounded-pill ${BLOCK}`} />
        </div>
        <div data-preview-row="" className={PREVIEW_ROW}>
          <div className="mt-6 w-full rounded-3xl border border-border p-3.5">
            <div className="mt-8 grid grid-cols-[200px_minmax(0,152px)] justify-center gap-3">
              <div className={`aspect-[200/327] rounded-2xl ${BLOCK}`} />
            </div>
            <div className="h-[52px]" />
            <div className={`${STATS_GRID} mt-4 border-t border-border pt-4`}>
              <div className={`h-10 ${BLOCK}`} />
              <div className={`h-10 ${BLOCK}`} />
              <div className={`h-10 ${BLOCK}`} />
            </div>
          </div>
        </div>
      </div>
      <div aria-hidden className="flex flex-col gap-4">
        <div className="flex min-h-10 items-center max-md:hidden">
          <span className="font-display text-title font-semibold text-text">
            {t("Your Measurements")}
          </span>
        </div>
        <div
          data-skeleton-banner=""
          className="flex items-center gap-3 rounded-card border border-border p-3"
        >
          <span className="size-9 shrink-0 rounded-pill bg-border/50" />
          <span className="flex min-w-0 flex-1 flex-col">
            <span className="flex h-[21px] items-center">
              <span className={`h-3 w-32 ${BLOCK}`} />
            </span>
            <span className="flex h-[18px] items-center">
              <span className={`h-2.5 w-3/5 ${BLOCK}`} />
            </span>
          </span>
        </div>
        <span className="flex h-[18px] items-center">
          <span className={`h-2.5 w-3/4 ${BLOCK}`} />
        </span>
        <div className="flex h-9 items-center rounded-card border border-border px-3">
          <span className={`h-2.5 w-40 ${BLOCK}`} />
        </div>
        <div className="flex justify-between">
          <div className="h-8 w-[120px] rounded-pill bg-border/50" />
          <div className="h-8 w-[81px] rounded-pill bg-border/50" />
        </div>
        <ul className="flex flex-col">
          {Array.from({ length: 10 }, (_, i) => (
            <li
              key={i}
              data-skeleton-row=""
              className="flex h-[46px] items-center justify-between border-b border-border px-1"
            >
              <span className={`h-2.5 w-28 ${BLOCK}`} />
              <span className={`h-2.5 w-14 ${BLOCK}`} />
            </li>
          ))}
        </ul>
        <div className={`h-12 w-full ${BLOCK}`} />
      </div>
    </div>
  );
}
