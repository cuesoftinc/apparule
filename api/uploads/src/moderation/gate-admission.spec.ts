import { GateAdmission } from "./gate-admission";

const late = () => new Error("late");

describe("GateAdmission", () => {
  beforeEach(() => jest.useFakeTimers());
  afterEach(() => jest.useRealTimers());

  it("admits an account up to its slots, then queues in arrival order", async () => {
    const admission = new GateAdmission(() => 2);
    const order: number[] = [];
    const a = await admission.acquire("a", Date.now() + 1000, late);
    await admission.acquire("a", Date.now() + 1000, late);
    const queued = [3, 4].map((n) =>
      admission.acquire("a", Date.now() + 1000, late).then(() => order.push(n)),
    );
    await Promise.resolve();
    expect(order).toEqual([]);
    a();
    await queued[0];
    expect(order).toEqual([3]);
  });

  it("frees a slot once, however often release is called", async () => {
    const admission = new GateAdmission(() => 2);
    const first = await admission.acquire("a", Date.now() + 1000, late);
    await admission.acquire("a", Date.now() + 1000, late);
    first();
    first();
    await admission.acquire("a", Date.now() + 1000, late);
    let fourth = false;
    admission.acquire("a", Date.now() + 1000, late).then(() => (fourth = true));
    await Promise.resolve();
    expect(fourth).toBe(false);
  });

  it("drops a waiter at its deadline without ever giving it a slot", async () => {
    const admission = new GateAdmission(() => 1);
    const release = await admission.acquire("a", Date.now() + 1000, late);
    const waiting = admission.acquire("a", Date.now() + 50, late);
    const behind = admission.acquire("a", Date.now() + 1000, late);
    const outcome = expect(waiting).rejects.toThrow("late");
    await jest.advanceTimersByTimeAsync(50);
    await outcome;
    release();
    await expect(behind).resolves.toEqual(expect.any(Function));
  });

  it("asks for the slot count again each time, so a shrinking count holds the queue", async () => {
    let slots = 3;
    const admission = new GateAdmission(() => slots);
    const held = await Promise.all(
      [1, 2, 3].map(() => admission.acquire("a", Date.now() + 1000, late)),
    );
    let admitted = 0;
    [1, 2].forEach(() =>
      admission.acquire("a", Date.now() + 1000, late).then(() => admitted++),
    );
    slots = 1;
    held[0]();
    held[1]();
    await Promise.resolve();
    expect(admitted).toBe(0);
    held[2]();
    await Promise.resolve();
    await Promise.resolve();
    expect(admitted).toBe(1);
  });
});
