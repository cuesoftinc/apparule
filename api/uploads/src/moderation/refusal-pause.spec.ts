import { RefusalPause, tryAgainIn } from "./refusal-pause";

const MIN = 60_000;
const HOUR = 60 * MIN;

describe("RefusalPause", () => {
  it("pauses an account for an hour from its fifth refusal within an hour", () => {
    const pause = new RefusalPause(5, HOUR, HOUR);
    for (let i = 0; i < 4; i++) pause.refused("a", i * MIN);
    expect(pause.remaining("a", 0, 4 * MIN)).toBe(0);
    pause.refused("a", 10 * MIN);
    expect(pause.remaining("a", 0, 10 * MIN)).toBe(HOUR);
    expect(pause.remaining("a", 0, 40 * MIN)).toBe(30 * MIN);
    expect(pause.remaining("a", 0, 70 * MIN)).toBe(0);
  });

  it("does not count refusals more than an hour apart as one burst", () => {
    const pause = new RefusalPause(5, HOUR, HOUR);
    for (let i = 0; i < 4; i++) pause.refused("a", i * MIN);
    pause.refused("a", 2 * HOUR);
    expect(pause.remaining("a", 0, 2 * HOUR)).toBe(0);
  });

  it("keeps each account's count apart", () => {
    const pause = new RefusalPause(5, HOUR, HOUR);
    for (let i = 0; i < 5; i++) pause.refused("a", i);
    expect(pause.remaining("b", 0, 10)).toBe(0);
    expect(pause.remaining("a", 0, 10)).toBeGreaterThan(0);
  });

  it("lets a ticket common issued after the pause began through", () => {
    const pause = new RefusalPause(5, HOUR, HOUR);
    for (let i = 0; i < 5; i++) pause.refused("a", i * MIN);
    expect(pause.remaining("a", 4 * MIN, 5 * MIN)).toBe(59 * MIN);
    expect(pause.remaining("a", 4 * MIN + 1, 5 * MIN)).toBe(0);
  });

  it("leaves the limit less its refusals in the window, never under one", () => {
    const pause = new RefusalPause(5, HOUR, HOUR);
    expect(pause.slots("a", 0)).toBe(5);
    pause.refused("a", 0);
    pause.refused("a", 10 * MIN);
    expect(pause.slots("a", 10 * MIN)).toBe(3);
    expect(pause.slots("b", 10 * MIN)).toBe(5);
    expect(pause.slots("a", HOUR + MIN)).toBe(4);
    for (let i = 0; i < 4; i++) pause.refused("a", 20 * MIN + i);
    expect(pause.slots("a", 21 * MIN)).toBe(1);
  });

  it("leaves no limit on concurrent uploads where the pause is off", () => {
    expect(new RefusalPause(0, HOUR, HOUR).slots("a")).toBe(Infinity);
  });

  it("names when to try again the way common does", () => {
    expect(tryAgainIn(1)).toBe("Try again in 1 minute.");
    expect(tryAgainIn(30 * MIN)).toBe("Try again in 30 minutes.");
    expect(tryAgainIn(3 * HOUR)).toBe("Try again in 3 hours.");
  });
});
