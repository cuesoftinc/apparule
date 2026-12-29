// What a person has typed into the measurements form and not saved yet, kept
// on this device so that a break in the middle of measuring loses nothing.
// These are body measurements: a draft belongs to one account and one form
// (measureDraftScope), lasts a week, gives way to a value typed later on any
// device, and goes when the form is saved, the client is deleted or the
// person signs out.
const PREFIX = "apparule.measure.draft.";
const LASTS_MS = 7 * 24 * 60 * 60 * 1000;

export interface MeasureDraft {
  /** Typed values in cm, by measure. */
  valuesCm: Record<string, number>;
  heightCm: number | null;
}

/** The account's id (a username can change) and whose form it is: "me", or a client's id. Null until the account is known: no draft. */
export const measureDraftScope = (
  accountId: string | undefined,
  whose: string,
): string | null => (accountId ? `${accountId}.${whose}` : null);

/** The draft of a form, unless it is over a week old or `typedAt`, the time of the newest typed set, is later. */
export function readMeasureDraft(
  scope: string | null,
  typedAt?: string,
): MeasureDraft | null {
  if (scope === null) return null;
  try {
    const raw = window.localStorage.getItem(PREFIX + scope);
    if (raw === null) return null;
    const draft = JSON.parse(raw) as Partial<MeasureDraft> & { at?: number };
    const at = draft.at ?? 0;
    if (Date.now() - at > LASTS_MS || (typedAt && Date.parse(typedAt) > at)) {
      window.localStorage.removeItem(PREFIX + scope);
      return null;
    }
    return {
      valuesCm: draft.valuesCm ?? {},
      heightCm: draft.heightCm ?? null,
    };
  } catch {
    return null; // storage blocked, or not a draft
  }
}

export function writeMeasureDraft(
  scope: string | null,
  draft: MeasureDraft | null,
): void {
  if (scope === null) return;
  try {
    if (draft === null) window.localStorage.removeItem(PREFIX + scope);
    else
      window.localStorage.setItem(
        PREFIX + scope,
        JSON.stringify({ ...draft, at: Date.now() }),
      );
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
