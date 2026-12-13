// One live WebGL context on the landing at a time (spec C85 §1.9): the See It
// First scenes and the open-source architecture map each claim the slot when
// they start drawing, and the holder they displace releases its context. A
// released part draws again by claiming the slot when it comes back in view.
export interface GlHolder {
  release(): void;
}

let holder: GlHolder | null = null;

/** Takes the slot, releasing whoever held it. */
export function claimGl(next: GlHolder): void {
  const previous = holder;
  holder = next;
  if (previous && previous !== next) previous.release();
}

/** Gives the slot up, when it is still this holder's. */
export function dropGl(gone: GlHolder): void {
  if (holder === gone) holder = null;
}
