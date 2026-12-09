/**
 * The upload pause as this gateway sees it (docs/flows/upload-gate.md section
 * 9): `limit` refusals within `windowMs` pause the account for `pauseMs` from
 * the latest, the rule api/common applies when it issues a ticket. Common's
 * check stops a paused account getting a new ticket; this one stops a ticket
 * issued before the pause began, still unexpired, reaching the gate again. A
 * ticket common issued after that has common's word that the account may
 * upload (a refusal staff overturned no longer counts there). It counts the
 * refusals this instance answered; the service runs one instance.
 */
export class RefusalPause {
  private readonly refusals = new Map<string, number[]>();

  constructor(
    private readonly limit: number,
    private readonly windowMs: number,
    private readonly pauseMs: number,
  ) {}

  /**
   * Milliseconds left of the pause for an upload on a ticket issued at
   * `issuedAt`; 0 when it may go to the gate.
   */
  remaining(
    account: string,
    issuedAt: number,
    now: number = Date.now(),
  ): number {
    if (this.limit < 1) return 0;
    const times = this.prune(account, now);
    let last: number | null = null;
    for (let i = this.limit - 1; i < times.length; i++) {
      if (times[i] - times[i - this.limit + 1] <= this.windowMs) {
        last = times[i];
      }
    }
    if (last === null || issuedAt > last) return 0;
    return Math.max(0, last + this.pauseMs - now);
  }

  /** Counts one refusal the gate answered for the account. */
  refused(account: string, now: number = Date.now()): void {
    if (this.limit < 1) return;
    const times = this.prune(account, now);
    times.push(now);
    this.refusals.set(account, times);
  }

  /**
   * How many of the account's uploads may be at the gate at once: `limit`
   * less its refusals within the window, never fewer than one. Unbounded
   * where the pause is off.
   */
  slots(account: string, now: number = Date.now()): number {
    if (this.limit < 1) return Infinity;
    const recent = this.prune(account, now).filter(
      (at) => now - at < this.windowMs,
    ).length;
    return Math.max(1, this.limit - recent);
  }

  private prune(account: string, now: number): number[] {
    const keep = this.windowMs + this.pauseMs;
    const times = (this.refusals.get(account) ?? []).filter(
      (at) => now - at < keep,
    );
    if (times.length === 0) this.refusals.delete(account);
    else this.refusals.set(account, times);
    return times;
  }
}

/** Rounded up like common's tryAgainIn: minutes under two hours, then hours. */
export const tryAgainIn = (waitMs: number): string => {
  const minutes = Math.max(1, Math.ceil(waitMs / 60_000));
  if (minutes < 120) {
    return minutes === 1
      ? "Try again in 1 minute."
      : `Try again in ${minutes} minutes.`;
  }
  return `Try again in ${Math.ceil(minutes / 60)} hours.`;
};
