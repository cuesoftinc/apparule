// Vault read model: which session the page shows, the values it shows, and
// the figures the 3D Body panel reads from it.
import { CM_PER_IN } from "@/lib/format";
import type { UnitSystem } from "@/lib/height";
import type { Measurement, MeasurementSession } from "@/models";

export const LOW_CONFIDENCE = 0.7;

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

/** name to the newest value across the sessions given (newest first). */
export function latestByName(
  sessions: MeasurementSession[],
): Map<string, Measurement> {
  const map = new Map<string, Measurement>();
  for (const session of sessions) {
    for (const m of session.measurements) {
      if (!map.has(m.name)) map.set(m.name, m);
    }
  }
  return map;
}

export function valueText(cm: number | undefined, system: UnitSystem): string {
  if (cm === undefined) return "—";
  return system === "metric"
    ? `${cm.toFixed(1)} cm`
    : `${(cm / CM_PER_IN).toFixed(1)} in`;
}

/** "Measured 12 days ago": whole days since the session was taken. */
export function measuredPhrase(iso: string, now: Date = new Date()): string {
  const days = Math.max(
    0,
    Math.floor((now.getTime() - new Date(iso).getTime()) / 86_400_000),
  );
  if (days === 0) return "Measured today";
  return days === 1 ? "Measured 1 day ago" : `Measured ${days} days ago`;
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

/** "Within 0.6 in" accuracy the confidence banner quotes. */
export function accuracyText(system: UnitSystem): string {
  return system === "metric" ? "1.5 cm" : "0.6 in";
}
