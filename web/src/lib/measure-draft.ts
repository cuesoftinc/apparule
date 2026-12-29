// What a person has typed into the measurements form and not saved yet, kept
// on this device so that a break in the middle of measuring loses nothing.
// One draft per form (`scope`: "me", or a client's id); saving removes it, and
// signing out removes them all: they are body measurements.
const PREFIX = "apparule.measure.draft.";

export interface MeasureDraft {
  /** Typed values in cm, by measure. */
  valuesCm: Record<string, number>;
  heightCm: number | null;
}

export function readMeasureDraft(scope: string): MeasureDraft | null {
  try {
    const raw = window.localStorage.getItem(PREFIX + scope);
    if (raw === null) return null;
    const draft = JSON.parse(raw) as Partial<MeasureDraft>;
    return {
      valuesCm: draft.valuesCm ?? {},
      heightCm: draft.heightCm ?? null,
    };
  } catch {
    return null; // storage blocked, or not a draft
  }
}

export function writeMeasureDraft(
  scope: string,
  draft: MeasureDraft | null,
): void {
  try {
    if (draft === null) window.localStorage.removeItem(PREFIX + scope);
    else window.localStorage.setItem(PREFIX + scope, JSON.stringify(draft));
  } catch {
    // storage blocked: the values last until the form closes
  }
}

export function clearMeasureDrafts(): void {
  try {
    for (const key of Object.keys(window.localStorage)) {
      if (key.startsWith(PREFIX)) window.localStorage.removeItem(key);
    }
  } catch {
    // storage blocked: there is nothing to remove
  }
}
