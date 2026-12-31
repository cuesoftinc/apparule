"use client";

// The shared "measurements are estimates" line, shown wherever a person sees
// their measurements: capture results, the Vault panel and an order snapshot.
import clsx from "clsx";
import { useT } from "@/i18n/I18nProvider";

export function AccuracyDisclaimer({ className }: { className?: string }) {
  const t = useT();
  return (
    <p
      data-testid="accuracy-disclaimer"
      className={clsx("text-caption text-text-2", className)}
    >
      {t("measureAccuracyDisclaimer")}
    </p>
  );
}

/** Stands above values read from photos, so nobody cuts cloth on them unchecked. */
export function PhotoEstimateNote({ className }: { className?: string }) {
  const t = useT();
  return (
    <p
      data-testid="photo-estimate"
      className={clsx("text-caption text-warn-text", className)}
    >
      {t("measurePhotoEstimate")}
    </p>
  );
}

/** The dot beside a value a photo reads less well; LessCertainNote above the list says what it means. */
export function LessCertainDot() {
  const t = useT();
  return (
    <span className="inline-flex shrink-0 items-center self-center">
      <span
        aria-hidden
        data-testid="less-certain"
        className="size-2 rounded-pill bg-warn"
      />
      <span className="sr-only">{t("measureLessCertain")}</span>
    </span>
  );
}

/** Explains the dot, once for a list; nothing when no value carries it. `confirm`: the tailor must ask before cutting. */
export function LessCertainNote({
  values,
  confirm = false,
  className,
}: {
  values: Iterable<{ less_certain?: boolean }>;
  confirm?: boolean;
  className?: string;
}) {
  const t = useT();
  if (![...values].some((v) => v.less_certain)) return null;
  return (
    <p
      data-testid="less-certain-note"
      className={clsx(
        "flex items-center gap-2 text-caption",
        confirm ? "text-warn-text" : "text-text-2",
        className,
      )}
    >
      <span aria-hidden className="size-2 shrink-0 rounded-pill bg-warn" />
      {t(confirm ? "measureConfirmBeforeCut" : "measureLessCertain")}
    </p>
  );
}
