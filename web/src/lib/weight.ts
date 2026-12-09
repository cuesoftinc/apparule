// A weight beside a height (R38): optional, typed in kg or lb, kept in kg.
import type { UnitSystem } from "@/lib/height";

export const WEIGHT_MIN_KG = 25;
export const WEIGHT_MAX_KG = 300;
const LB_PER_KG = 2.20462;

/** The weight a person typed, in kg, or null for none or out of range. */
export function weightKgFromText(
  text: string,
  system: UnitSystem,
): number | null {
  const n = Number(text.trim());
  if (text.trim() === "" || !Number.isFinite(n) || n <= 0) return null;
  const kg = system === "metric" ? n : n / LB_PER_KG;
  const rounded = Math.round(kg * 10) / 10;
  return rounded >= WEIGHT_MIN_KG && rounded <= WEIGHT_MAX_KG ? rounded : null;
}

export function weightText(kg: number, system: UnitSystem): string {
  return system === "metric"
    ? `${kg.toFixed(1)} kg`
    : `${(kg * LB_PER_KG).toFixed(0)} lb`;
}
