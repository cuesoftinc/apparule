// R38: the optional weight beside the height, in kilograms or pounds with the
// height's own unit system, stored as canonical kg.
import type { UnitSystem } from "./height";

export const WEIGHT_MIN_KG = 25;
export const WEIGHT_MAX_KG = 300;
const LB_PER_KG = 2.20462;

/** "25 to 300 kg" or "55 to 661 lb". */
export function weightRangeText(system: UnitSystem): string {
  return system === "metric"
    ? `${WEIGHT_MIN_KG} to ${WEIGHT_MAX_KG} kg`
    : `${Math.round(WEIGHT_MIN_KG * LB_PER_KG)} to ${Math.round(WEIGHT_MAX_KG * LB_PER_KG)} lb`;
}

/** The typed number in canonical kg to 0.1, or null when blank or out of range. */
export function weightKgFromText(
  text: string,
  system: UnitSystem,
): number | null {
  if (text.trim() === "") return null;
  const value = Number(text);
  if (!Number.isFinite(value)) return null;
  const kg =
    Math.round((system === "metric" ? value : value / LB_PER_KG) * 10) / 10;
  return kg >= WEIGHT_MIN_KG && kg <= WEIGHT_MAX_KG ? kg : null;
}

/** What a box shows for a stored kg: 0.1 kg, or whole pounds. */
export function weightTextFromKg(
  kg: number | null,
  system: UnitSystem,
): string {
  if (kg === null) return "";
  return system === "metric" ? String(kg) : String(Math.round(kg * LB_PER_KG));
}
