import type {
  MeasurementSession,
  MeasurementTemplate,
} from "@/models/entities/measurement";

type List = MeasurementTemplate | null | undefined;

/** Measures a photo reads too far out for a tailor (api/common service/photo_measures.go photoTooFarOut). */
const TOO_FAR_OUT: Record<MeasurementTemplate, string[]> = {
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

/** Held by the list it was scanned on or by the person's list now; one not known counts as both. */
export function photoUnsafe(sessionId: string, now: List, name: string) {
  const refuses = (list: List) =>
    list
      ? TOO_FAR_OUT[list].includes(name)
      : TOO_FAR_OUT.women.includes(name) || TOO_FAR_OUT.men.includes(name);
  return refuses(scannedOn.get(sessionId)) || refuses(now);
}

/** A copy of the set with those readings marked, as api/common's tailorMarked. */
export function tailorMarked(
  s: MeasurementSession,
  now: List,
): MeasurementSession {
  const photo = s.method !== "manual";
  return {
    ...s,
    measurements: s.measurements.map((m) =>
      photo && m.source === "pipeline" && photoUnsafe(s.id, now, m.name)
        ? { ...m, not_for_tailor: true }
        : { ...m },
    ),
  };
}
