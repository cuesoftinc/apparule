// Vault read model: which session the page shows, the values it shows, and
// the figures the 3D Body panel reads from it.
import { CM_PER_IN } from "@/lib/format";
import type { UnitSystem } from "@/lib/height";
import type { Measurement, MeasurementSession } from "@/models";
import { tNow } from "@/i18n/marker";

const LOW_CONFIDENCE = 0.7;

/** A value the page marks as less certain: the one rule for a row's dot and for the banner above the rows. */
export const isLow = (m: Measurement): boolean =>
  m.less_certain === true ||
  (m.confidence !== null && m.confidence < LOW_CONFIDENCE);

/** Newest first, complete sessions only. */
export function completeSessions(
  sessions: MeasurementSession[],
): MeasurementSession[] {
  return sessions
    .filter((s) => s.status === "complete")
    .sort(
      (a, b) =>
        new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
    );
}

/** A correction row (flows/vault.md §2) stands in for the read it corrects. */
export const isCorrection = (m: Measurement): boolean =>
  m.source === "manual_correction";

/** One measure of a session: the value in use and, once corrected, the original. */
export interface MeasureRead {
  name: string;
  current: Measurement;
  /** The pipeline read a correction stands in for; null until corrected. */
  original: Measurement | null;
}

/**
 * The session's measures in first-seen order. Corrections are appended after
 * the pipeline rows and never overwrite them, so the latest correction is the
 * value in use and the pipeline read is kept as the original.
 */
export function sessionReads(
  session: Pick<MeasurementSession, "measurements">,
): MeasureRead[] {
  const order: string[] = [];
  const current = new Map<string, Measurement>();
  const original = new Map<string, Measurement>();
  for (const m of session.measurements) {
    if (!current.has(m.name)) order.push(m.name);
    if (isCorrection(m)) {
      current.set(m.name, m);
      continue;
    }
    if (!original.has(m.name)) original.set(m.name, m);
    const held = current.get(m.name);
    if (held === undefined || !isCorrection(held)) current.set(m.name, m);
  }
  return order.map((name) => {
    const value = current.get(name) as Measurement;
    return {
      name,
      current: value,
      original: isCorrection(value) ? (original.get(name) ?? null) : null,
    };
  });
}

/** The values in use for a session, one per measure. */
export function currentMeasurements(
  session: Pick<MeasurementSession, "measurements">,
): Measurement[] {
  return sessionReads(session).map((read) => read.current);
}

/** name to the newest value across the sessions given (newest first); a less certain reading never covers an older typed value. */
export function latestByName(
  sessions: MeasurementSession[],
): Map<string, Measurement> {
  const map = new Map<string, Measurement>();
  for (const session of sessions) {
    for (const m of currentMeasurements(session)) {
      const newer = map.get(m.name);
      if (!newer || (newer.less_certain && !m.less_certain)) map.set(m.name, m);
    }
  }
  return map;
}

/**
 * What the typed form may start with: the newest value a person typed for each
 * measure, kept when a later photo reads it too. A photo reading left in the
 * form would be saved as a typed one and lose its estimate label. The API files
 * a typed session's rows as "pipeline", so the session tells.
 */
export function typedValues(
  newestFirst: readonly {
    method: string;
    created_at: string;
    measurements: Measurement[];
  }[],
): { cm: Record<string, number>; toFloor: string[]; at?: string } {
  const cm: Record<string, number> = {};
  const toFloor: string[] = [];
  for (const session of newestFirst) {
    for (const m of currentMeasurements(session)) {
      if (session.method !== "manual" && !isCorrection(m)) continue;
      // A typed set that only repeats a photo reading: a value a person typed is never less certain.
      if (m.less_certain) continue;
      if (cm[m.name] !== undefined) continue;
      cm[m.name] = m.value_cm;
      if (m.to_floor) toFloor.push(m.name);
    }
  }
  const at = newestFirst.find((s) => s.method === "manual")?.created_at;
  return { cm, toFloor, at };
}

export function valueText(cm: number | undefined, system: UnitSystem): string {
  if (cm === undefined) return "—";
  return system === "metric"
    ? tNow("{cm} cm", { cm: cm.toFixed(1) })
    : tNow("{value} in", { value: (cm / CM_PER_IN).toFixed(1) });
}

/** "Measured 12 days ago": whole days since the session was taken. */
export function measuredPhrase(iso: string, now: Date = new Date()): string {
  const days = Math.max(
    0,
    Math.floor((now.getTime() - new Date(iso).getTime()) / 86_400_000),
  );
  if (days === 0) return tNow("Measured today");
  return days === 1
    ? tNow("Measured 1 day ago")
    : tNow("Measured {days} days ago", { days: days });
}

/**
 * R38: a scan measured without a weight reads its girths less accurately.
 * The result's own flag wins; without one, a missing weight says it. A tape
 * entry is never asked for a weight.
 */
export function weightMissing(session: MeasurementSession): boolean {
  if (session.method === "manual") return false;
  const flag = session.pipeline_meta?.weight_missing;
  if (typeof flag === "boolean") return flag;
  return (session.input_weight_kg ?? null) === null;
}

/**
 * capture-qc.md §3: the API flags a scan whose results do not fit the typed
 * height as `pipeline_meta.qc.height_suspect`. A tape entry has no height.
 */
export function heightSuspect(session: MeasurementSession): boolean {
  if (session.method === "manual") return false;
  const meta = session.pipeline_meta;
  const qc = meta?.qc;
  if (qc !== null && typeof qc === "object") {
    return (qc as { height_suspect?: unknown }).height_suspect === true;
  }
  return meta?.height_suspect === true;
}

/** The values a copied text holds: where a reading is less certain, what the person typed for that measure in any saved set stands instead. */
export function withTyped(
  values: Iterable<Measurement>,
  sessions: readonly MeasurementSession[],
): Measurement[] {
  const typed = typedValues(sessions);
  return [...values].map((m) =>
    m.less_certain && typed.cm[m.name] !== undefined
      ? {
          ...m,
          value_cm: typed.cm[m.name],
          source: "manual_correction",
          confidence: null,
          less_certain: undefined,
          to_floor: typed.toFloor.includes(m.name) || undefined,
        }
      : m,
  );
}
