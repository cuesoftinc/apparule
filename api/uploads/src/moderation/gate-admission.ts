/** An account's wait for its turn at the gate. */
interface Waiter {
  grant: (release: () => void) => void;
  timer: ReturnType<typeof setTimeout>;
}

/**
 * Admits one account's uploads to the gate at most `slots(account)` at a time
 * and queues the rest in arrival order. Per instance, like RefusalPause.
 */
export class GateAdmission {
  private readonly active = new Map<string, number>();
  private readonly queues = new Map<string, Waiter[]>();

  constructor(private readonly slots: (account: string) => number) {}

  /**
   * Resolves with the function that frees the slot, once the account has one.
   * Rejects with `late()` when `deadline` (epoch ms) passes first; the slot is
   * never taken then.
   */
  acquire(
    account: string,
    deadline: number,
    late: () => Error,
  ): Promise<() => void> {
    const queue = this.queues.get(account) ?? [];
    if (queue.length === 0 && this.free(account)) {
      return Promise.resolve(this.take(account));
    }
    return new Promise((resolve, reject) => {
      const waiter: Waiter = {
        grant: resolve,
        timer: setTimeout(
          () => {
            const waiting = this.queues.get(account) ?? [];
            waiting.splice(waiting.indexOf(waiter), 1);
            if (waiting.length === 0) this.queues.delete(account);
            reject(late());
          },
          Math.max(0, deadline - Date.now()),
        ),
      };
      queue.push(waiter);
      this.queues.set(account, queue);
    });
  }

  private free(account: string): boolean {
    return (this.active.get(account) ?? 0) < this.slots(account);
  }

  private take(account: string): () => void {
    this.active.set(account, (this.active.get(account) ?? 0) + 1);
    let released = false;
    return () => {
      if (released) return;
      released = true;
      const left = (this.active.get(account) ?? 1) - 1;
      if (left > 0) this.active.set(account, left);
      else this.active.delete(account);
      this.admit(account);
    };
  }

  private admit(account: string): void {
    const queue = this.queues.get(account);
    while (queue && queue.length > 0 && this.free(account)) {
      const waiter = queue.shift() as Waiter;
      clearTimeout(waiter.timer);
      waiter.grant(this.take(account));
    }
    if (queue && queue.length === 0) this.queues.delete(account);
  }
}
