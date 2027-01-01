import type {
  MeasurementSession,
  MeasurementTemplate,
} from "@/models/entities/measurement";

type List = MeasurementTemplate | null | undefined;

/** Measures a photo reads less well (api/common service/photo_measures.go lessCertain). */
const LESS_CERTAIN: Record<MeasurementTemplate, string[]> = {
  women: [
    ...["shoulder", "under_bust", "shoulder_to_waist", "waist", "half_length"],
    ...["waist_to_knee", "gown_length", "skirt_length", "trouser_length"],
    ...["thigh", "sleeve_length", "sleeve_width"],
  ],
  men: [
    ...["shoulder", "thigh", "shin", "waist_to_knee", "trouser_length"],
    ...["sleeve_length", "neck"],
  ],
};

/** The list each mock scan was read against; a seeded one names none. */
const scannedOn = new Map<string, MeasurementTemplate>();

export function noteScan(sessionId: string, list: MeasurementTemplate) {
  scannedOn.set(sessionId, list);
}

/** Marked by the list it was scanned on or by the person's list now; one not known counts as both. */
export function lessCertain(sessionId: string, now: List, name: string) {
  const marks = (list: List) =>
    list
      ? LESS_CERTAIN[list].includes(name)
      : LESS_CERTAIN.women.includes(name) || LESS_CERTAIN.men.includes(name);
  return marks(scannedOn.get(sessionId)) || marks(now);
}

/** A copy of the set with those readings marked, as api/common's readMeasurements. */
export function readMeasurements(
  s: MeasurementSession,
  now: List,
): MeasurementSession {
  const photo = s.method !== "manual";
  return {
    ...s,
    measurements: s.measurements.map((m) =>
      photo && m.source === "pipeline" && lessCertain(s.id, now, m.name)
        ? {
            ...m,
            less_certain: true,
            confidence: Math.min(m.confidence ?? 1, 0.69),
          }
        : { ...m },
    ),
  };
}
