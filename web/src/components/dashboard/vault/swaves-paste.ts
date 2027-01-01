// The text Swaves' paste reader (swaves-website src/lib/measurement-paste.ts)
// fills its measurement fields from, R9.
import type { Measurement } from "@/models";
import type { MeasurementTemplate } from "@/models/entities/measurement";
import { measureLabel } from "@/components/ui/ManualMeasureRow";
import { LESS_CERTAIN_MARK, lessCertainLine } from "./measurements-share";

type SwavesField = readonly [key: string, label: string];

/**
 * Swaves' own measure labels per template, in its field order
 * (swaves-website src/models/static/measurements-group.ts); a measure
 * Swaves has no field for is not written.
 */
const SWAVES_FIELDS: Record<MeasurementTemplate, readonly SwavesField[]> = {
  women: [
    ["shoulder", "Shoulder"],
    ["bust", "Bust"],
    ["under_bust", "Under Bust"],
    ["bust_span", "Bust Span"],
    ["waist", "Waist"],
    ["shoulder_to_bust_point", "Shoulder to Bust Point"],
    ["shoulder_to_under_bust", "Shoulder to Under Bust"],
    ["shoulder_to_waist", "Shoulder to Waist"],
    ["half_length", "Half Length"],
    ["waist_to_knee", "Waist to Knee"],
    ["gown_length", "Gown Length"],
    ["skirt_length", "Skirt Length"],
    ["trouser_length", "Trouser Length"],
    ["thigh", "Thigh"],
    ["knee", "Knee"],
    ["sleeve_length", "Sleeve Length"],
    ["sleeve_width", "Sleeve Width"],
  ],
  men: [
    ["shoulder", "Shoulder"],
    ["chest", "Chest"],
    ["waist", "Waist"],
    ["top_length", "Top Length"],
    ["thigh", "Thigh"],
    ["hip", "Hip"],
    ["knee", "Knee"],
    ["shin", "Shin"],
    ["waist_to_knee", "Waist to Knee"],
    ["trouser_length", "Trouser Length"],
    ["trouser_inseam", "Trouser Inseam"],
    ["biceps", "Biceps"],
    ["sleeve_length", "Sleeve Length"],
    ["neck", "Neck"],
  ],
};

const CM_PER_IN = 2.54;

/** Swaves cuts to what it is given: it can't be told that a length goes to the floor or that a value is less certain. */
export const notForSwaves = (m: Measurement): boolean =>
  m.to_floor === true || m.less_certain === true;

/**
 * A `Template:` line, then one `Label: value unit` line per latest measure
 * Swaves has a field for, to one decimal. A measure with no unit would be
 * read as inches, so every line carries its own. Empty when none match.
 * `template` undefined reads as the template holding the most measures; a
 * template that matches none of them falls to the other.
 * What is notForSwaves is left out, unless the text goes to people too (`forPeople`): then its line carries the label or the mark that
 * Swaves' reader does not take, so a person reads it and Swaves leaves the field empty.
 */
export function swavesPasteText(
  latest: readonly Measurement[],
  unit: "cm" | "in",
  template?: MeasurementTemplate,
  forPeople = false,
): string {
  const byName = new Map(latest.map((m) => [m.name, m]));
  const linesFor = (which: MeasurementTemplate): string[] =>
    SWAVES_FIELDS[which].flatMap(([key, label]) => {
      const m = byName.get(key);
      if (!m || (notForSwaves(m) && !forPeople)) return [];
      const value = unit === "in" ? m.value_cm / CM_PER_IN : m.value_cm;
      return [
        `${m.to_floor ? measureLabel(m) : label}: ${value.toFixed(1)} ${unit}${m.less_certain ? LESS_CERTAIN_MARK : ""}`,
      ];
    });

  const lines = { women: linesFor("women"), men: linesFor("men") };
  const chosen: MeasurementTemplate =
    template ?? (lines.men.length > lines.women.length ? "men" : "women");
  const picked =
    lines[chosen].length > 0 ? chosen : chosen === "men" ? "women" : "men";
  if (lines[picked].length === 0) return "";
  return [
    `Template: ${picked === "men" ? "Men" : "Women"}`,
    ...lines[picked],
    ...lessCertainLine(
      SWAVES_FIELDS[picked].flatMap(([key]) => {
        const m = byName.get(key);
        return m && forPeople ? [m] : [];
      }),
    ),
  ].join("\n");
}
