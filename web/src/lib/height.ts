// C68: height is entered in feet and inches or in centimetres and stored as
// centimetres; the unit system (ft in or cm) starts from the region and then
// remembers the last pick.
import { CM_PER_IN } from "./format";
import { tNow } from "@/i18n/marker";

export type UnitSystem = "imperial" | "metric";

/** flows/vault.md §1 height contract (canonical cm), 39 to 91 in. */
export const HEIGHT_MIN_CM = 100;
export const HEIGHT_MAX_CM = 230;
export const HEIGHT_MIN_IN = 39;
export const HEIGHT_MAX_IN = 91;

const IMPERIAL_REGIONS = new Set(["US", "LR", "MM"]);

/** Imperial where the region measures people in feet and inches, else metric. */
export function systemForLocale(locale: string | undefined): UnitSystem {
  const region = locale?.split("-")[1]?.toUpperCase();
  return region && IMPERIAL_REGIONS.has(region) ? "imperial" : "metric";
}

export function ftInToInches(ft: number, inches: number): number {
  return ft * 12 + inches;
}

export function cmToFtIn(cm: number): { ft: number; inches: number } {
  const total = Math.round(cm / CM_PER_IN);
  return { ft: Math.floor(total / 12), inches: total % 12 };
}

/** "5 ft 8 in" or "173 cm". */
export function formatHeight(cm: number, system: UnitSystem): string {
  if (system === "metric") return tNow("{cm} cm", { cm: Math.round(cm) });
  const { ft, inches } = cmToFtIn(cm);
  return `${ft} ft ${inches} in`;
}

export function heightRangeText(system: UnitSystem): string {
  return system === "metric"
    ? `Enter a height from ${HEIGHT_MIN_CM} to ${HEIGHT_MAX_CM} cm.`
    : "Enter a height from 3 ft 3 in to 7 ft 7 in.";
}

export interface HeightText {
  cm: string;
  ft: string;
  inches: string;
}

export function heightTextFromCm(cm: number | null): HeightText {
  if (cm === null) return { cm: "", ft: "", inches: "" };
  const { ft, inches } = cmToFtIn(cm);
  return { cm: String(Math.round(cm)), ft: String(ft), inches: String(inches) };
}

/** The entered height in canonical cm, or null when blank or out of range. */
export function heightCmFromText(
  text: HeightText,
  system: UnitSystem,
): number | null {
  if (system === "metric") {
    const cm = Number(text.cm);
    if (text.cm.trim() === "" || !Number.isFinite(cm)) return null;
    return cm >= HEIGHT_MIN_CM && cm <= HEIGHT_MAX_CM ? cm : null;
  }
  const ft = Number(text.ft);
  const inches = text.inches.trim() === "" ? 0 : Number(text.inches);
  if (text.ft.trim() === "" || !Number.isFinite(ft) || !Number.isFinite(inches))
    return null;
  if (!Number.isInteger(ft) || inches < 0 || inches >= 12) return null;
  const total = ftInToInches(ft, inches);
  if (total < HEIGHT_MIN_IN || total > HEIGHT_MAX_IN) return null;
  const cm = Math.round(total * CM_PER_IN * 10) / 10;
  return Math.min(HEIGHT_MAX_CM, Math.max(HEIGHT_MIN_CM, cm));
}

/** True when anything is typed in the active system's boxes. */
export function heightTextTouched(
  text: HeightText,
  system: UnitSystem,
): boolean {
  return system === "metric"
    ? text.cm.trim() !== ""
    : text.ft.trim() !== "" || text.inches.trim() !== "";
}
