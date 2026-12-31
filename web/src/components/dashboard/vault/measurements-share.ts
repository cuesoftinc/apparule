// A-11 measurement share text (decisions.md, ratified 2026-07-31) — the
// WhatsApp-to-tailor flow: latest values as readable lines in the active
// display unit, plus the product link. Shared by the vault Share action
// and the post share sheet's opt-in.
import { formatCm } from "@/lib/format";
import type { Measurement } from "@/models";
import { measureLabel } from "@/components/ui/ManualMeasureRow";
import { siteUrl } from "@/lib/site";
import { tNow } from "@/i18n/marker";

/** The product link the text ends with: this deployment's public origin. */
export const APPARULE_LINK = siteUrl();

/** Behind a value a photo reads less well, wherever a list is plain text; lessCertainLine under the list explains it. */
export const LESS_CERTAIN_MARK = " *";

/** The line that explains LESS_CERTAIN_MARK, when one of the values carries it. */
export const lessCertainLine = (values: readonly Measurement[]): string[] =>
  values.some((m) => m.less_certain)
    ? [`* ${tNow("This one is less certain. You may want to confirm it.")}`]
    : [];

/**
 * "My measurements (Apparule)" + one line per latest value + the link.
 * Values speak the display unit (inches by default, A-9); the order is
 * the vault's latest-per-metric order (template order after a scan).
 */
export function measurementsShareText(
  latest: Measurement[],
  unit: "cm" | "in" = "in",
): string {
  const lines = latest.map(
    (m) =>
      `${measureLabel(m)}: ${formatCm(m.value_cm, unit)}${m.less_certain ? LESS_CERTAIN_MARK : ""}`,
  );
  return [
    "My measurements (Apparule)",
    ...lines,
    ...lessCertainLine(latest),
    APPARULE_LINK,
  ].join("\n");
}
